// SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
// SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
// SPDX-FileCopyrightText: Copyright Contributors to the Sentin8:Dash
// SPDX-License-Identifier: Apache-2.0

// lib/widgets/command_panel.dart - the persistent Command Center chat panel
// (DESIGN.md §5.1). It lives on the right edge of every environment-scoped
// shell page so an operator can refine the environment by talking to the
// fleet's own model without leaving the page they are on.
//
// Presentational only (DESIGN.md §8 invariant 9): the panel never stores a
// draft, never applies a proposed blueprint on its own, and never approves a
// plan from the chat input. Every change goes through the Sentin8:Command
// chat contract (`/proxy/command/v1/environment-chats...`) and the operator's
// explicit, separately-approved action on the Command Center page.

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../auth_provider.dart';
import '../services.dart';
import '../test_bridge.dart';
import '../theme/design_system.dart';

/// The persistent Command Center panel (DESIGN.md §5.1).
class CommandPanel extends StatefulWidget {
  /// The environment the panel is bound to.
  final String envId;

  /// Called on collapse/expand so the shell can reflow its page content.
  final VoidCallback? onToggle;

  /// Initial open state (persisted by the shell).
  final bool initiallyOpen;

  const CommandPanel({
    super.key,
    required this.envId,
    this.onToggle,
    this.initiallyOpen = false,
  });

  @override
  State<CommandPanel> createState() => _CommandPanelState();
}

class _CommandPanelState extends State<CommandPanel> {
  static const _panelStorageKey = 'sentin8.command.panel.open';
  static const _conversationStorageKey = 'sentin8.command.panel.conversation_id';

  final TextEditingController _input = TextEditingController();
  final List<Map<String, String>> _messages = [];
  Map<String, dynamic>? _chat;
  String? _model;
  bool _open = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open = widget.initiallyOpen || _storedOpen();
    _restoreConversationId();
    _resolveModel();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  bool _storedOpen() {
    try {
      return web.window.localStorage.getItem(_panelStorageKey) == 'true';
    } catch (_) {
      return false;
    }
  }

  void _setOpen(bool value) {
    setState(() => _open = value);
    try {
      web.window.localStorage.setItem(_panelStorageKey, value ? 'true' : 'false');
    } catch (_) {}
    widget.onToggle?.call();
  }

  /// The model is discovered, not typed (DESIGN.md §5.1): ask the in-fleet
  /// runtime which model is the active chat seat and use `infer/<id>`.
  Future<void> _resolveModel() async {
    try {
      final services = AuthProvider.instance.services;
      if (services == null) return;
      final res = await services.infer.get('/v1/models');
      // ApiClient wraps a JSON array in {'data': [...]}.
      final models = (res['data'] as List?) ?? const [];
      String active = '';
      for (final m in models) {
        if (m is Map && m['status'] == 'active_chat') {
          active = (m['id'] ?? '').toString();
          break;
        }
      }
      if (!mounted) return;
      setState(() => _model = active.isEmpty ? null : 'infer/$active');
    } catch (_) {
      if (!mounted) return;
      setState(() => _model = null);
    }
  }

  /// Resume the last panel conversation for this env, if any.
  void _restoreConversationId() {
    try {
      final id = web.window.localStorage.getItem('$_conversationStorageKey.${widget.envId}');
      if (id != null && id.isNotEmpty) {
        _loadChat(id);
      }
    } catch (_) {}
  }

  Future<void> _loadChat(String id) async {
    try {
      final services = AuthProvider.instance.services!.scoped(targetEnvId: widget.envId);
      final chat = await services.command.get('/v1/environment-chats/$id');
      if (!mounted) return;
      setState(() {
        _chat = Map<String, dynamic>.from(chat);
        _hydrateMessages(_chat!);
      });
      setCommandConversationBridge(id);
    } catch (_) {
      // A stale/foreign conversation id is dropped; a fresh one is created on
      // the next send (DESIGN.md §5.1).
      try {
        web.window.localStorage.removeItem('$_conversationStorageKey.${widget.envId}');
      } catch (_) {}
    }
  }

  void _hydrateMessages(Map<String, dynamic> chat) {
    final items = (chat['messages'] as List?) ?? const [];
    _messages.clear();
    for (final raw in items) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final content = item['content'];
      String text = '';
      if (content is Map && content['text'] != null) {
        text = content['text'].toString();
      } else if (content is String) {
        text = content;
      } else {
        text = content?.toString() ?? '';
      }
      _messages.add({
        'role': item['role'] == 'user' ? 'operator' : 'assistant',
        'text': text,
      });
    }
  }

  /// Ensure a Command Center conversation exists for this env, then return its
  /// id. Reuses the resumed conversation; creates one from the env's current
  /// blueprint otherwise.
  Future<Map<String, dynamic>> _ensureChat() async {
    if (_chat != null) return _chat!;
    final services = AuthProvider.instance.services!.scoped(targetEnvId: widget.envId);
    final orgId = await _resolveOrgId(services);
    final deployment = 'main';
    final chat = await services.command.post('/v1/environment-chats', body: {
      'title': 'Environment command center',
      'deployment': deployment,
      'org_id': orgId,
      'target_env_id': widget.envId,
      'blueprint': _initialBlueprint(deployment),
    });
    _chat = Map<String, dynamic>.from(chat);
    final id = _chat!['id']?.toString() ?? '';
    if (id.isNotEmpty) {
      setCommandConversationBridge(id);
      try {
        web.window.localStorage.setItem('$_conversationStorageKey.${widget.envId}', id);
      } catch (_) {}
    }
    return _chat!;
  }

  /// The env's org id, resolved through the scoped environment record.
  Future<String> _resolveOrgId(Sentin8Services services) async {
    final env = await services.sys.get('/v1/env/${widget.envId}');
    final orgId = env['org_id']?.toString();
    if (orgId == null || orgId.isEmpty) {
      throw StateError('environment has no organization');
    }
    return orgId;
  }

  /// The seed blueprint envelope for a fresh panel conversation. The
  /// environment's own services arrive at the model's draft_projection; this
  /// envelope only binds the target.
  Map<String, dynamic> _initialBlueprint(String deployment) => {
        'apiVersion': 'sentin8.io/environment/v1',
        'kind': 'EnvironmentBlueprint',
        'target': {
          'deployment': deployment,
          'organization': 'sys',
          'environment': 'ops',
        },
      };

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    if (_model == null) {
      setState(() => _error = 'No active chat model is enrolled on this fleet.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final services = AuthProvider.instance.services!.scoped(targetEnvId: widget.envId);
      final chat = await _ensureChat();
      final revision = chat['revision'] ?? 0;
      try {
        final turn = await services.command.post(
          '/v1/environment-chats/${chat['id']}/turns',
          body: {
            'expected_revision': revision,
            'input': text,
            'model': _model,
          },
        );
        if (!mounted) return;
        setState(() {
          _messages.add({'role': 'operator', 'text': text});
          _messages.add({
            'role': 'assistant',
            'text': turn['explanation']?.toString() ?? '',
          });
          if (turn['chat'] is Map) {
            _chat = Map<String, dynamic>.from(turn['chat'] as Map);
          }
          _input.clear();
        });
        setCommandPanelSendBridge(_messages.length);
      } on Exception catch (e) {
        // A 409 means the draft moved under us: reload the transcript instead
        // of re-posting blindly (DESIGN.md §5.1).
        if (e.toString().contains('409')) {
          await _loadChat(chat['id'].toString());
          if (!mounted) return;
          setState(() => _error = 'The draft changed; transcript refreshed. Send again.');
        } else {
          rethrow;
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return _RailButton(onPressed: () => _setOpen(true));
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 380,
      decoration: const BoxDecoration(
        color: Sentin8DesignTokens.carbonBlack,
        border: Border(left: BorderSide(color: Sentin8DesignTokens.glassBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          const Divider(height: 1, color: Sentin8DesignTokens.glassBorder),
          Expanded(
            child: _messages.isEmpty
                ? _emptyState()
                : ListView.builder(
                    padding: const EdgeInsets.all(Sentin8DesignTokens.space2),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) => _bubble(_messages[i]),
                  ),
          ),
          if (_error != null) _errorBanner(_error!),
          const Divider(height: 1, color: Sentin8DesignTokens.glassBorder),
          _composer(),
        ],
      ),
    );
  }

  Widget _header() {
    final modelLabel = _model ?? 'no active model';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Sentin8DesignTokens.space3,
        vertical: Sentin8DesignTokens.space2,
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, size: 18, color: Sentin8DesignTokens.royalGold),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Command Center',
              style: TextStyle(
                color: Sentin8DesignTokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Tooltip(
            message: modelLabel,
            child: IconButton(
              icon: const Icon(Icons.close, size: 18, color: Sentin8DesignTokens.textSecondary),
              onPressed: () => _setOpen(false),
              tooltip: 'Collapse Command Center panel',
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sentin8DesignTokens.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.chat_bubble_outline, size: 32, color: Sentin8DesignTokens.textMuted),
            const SizedBox(height: Sentin8DesignTokens.space2),
            const Text(
              'Ask the fleet model to change this environment.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Sentin8DesignTokens.textSecondary),
            ),
            if (_model == null)
              const Padding(
                padding: EdgeInsets.only(top: Sentin8DesignTokens.space2),
                child: Text(
                  'No active chat model is enrolled on this fleet - an operator '
                  'must activate one.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Sentin8DesignTokens.textMuted, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(Map<String, String> message) {
    final isOperator = message['role'] == 'operator';
    return Align(
      alignment: isOperator ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: isOperator
              ? Sentin8DesignTokens.matteGraphite
              : Sentin8DesignTokens.glassFill,
          borderRadius: BorderRadius.circular(Sentin8DesignTokens.radiusSm),
          border: Border.all(color: Sentin8DesignTokens.glassBorder),
        ),
        child: Text(
          message['text'] ?? '',
          style: const TextStyle(color: Sentin8DesignTokens.textPrimary, fontSize: 13),
        ),
      ),
    );
  }

  Widget _errorBanner(String error) {
    return Container(
      color: Sentin8DesignTokens.errorCrimson.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(
        horizontal: Sentin8DesignTokens.space3,
        vertical: Sentin8DesignTokens.space1,
      ),
      child: Text(
        error,
        style: const TextStyle(color: Sentin8DesignTokens.errorCrimson, fontSize: 12),
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.all(Sentin8DesignTokens.space2),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              enabled: !_busy,
              minLines: 1,
              maxLines: 4,
              style: const TextStyle(color: Sentin8DesignTokens.textPrimary, fontSize: 13),
              decoration: const InputDecoration(
                hintText: 'Describe the change...',
                hintStyle: TextStyle(color: Sentin8DesignTokens.textMuted, fontSize: 13),
                isDense: true,
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.send, size: 18),
            color: Sentin8DesignTokens.royalGold,
            tooltip: 'Send to Command Center',
          ),
        ],
      ),
    );
  }
}

/// The collapsed affordance: a slim right-edge strip that opens the panel.
class _RailButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _RailButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      decoration: const BoxDecoration(
        color: Sentin8DesignTokens.carbonBlack,
        border: Border(left: BorderSide(color: Sentin8DesignTokens.glassBorder)),
      ),
      child: Center(
        child: IconButton(
          onPressed: onPressed,
          icon: const Icon(Icons.auto_awesome, size: 18),
          color: Sentin8DesignTokens.royalGold,
          tooltip: 'Open Command Center',
        ),
      ),
    );
  }
}
