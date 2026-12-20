// SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
// SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
// SPDX-FileCopyrightText: Copyright Contributors to the Sentin8:Dash
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sentin8/sentin8.dart' hide GlassPanel;
import 'package:web/web.dart' as web;

import '../auth_provider.dart';
import '../theme/design_system.dart';
import '../test_bridge.dart';

class CommandCenterPage extends StatefulWidget {
  final String envId;

  const CommandCenterPage({super.key, required this.envId});

  @override
  State<CommandCenterPage> createState() => _CommandCenterPageState();
}

class _CommandCenterPageState extends State<CommandCenterPage> {
  final TextEditingController _message = TextEditingController();
  final TextEditingController _conversation = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _deployment = TextEditingController(text: 'main');
  final TextEditingController _organization = TextEditingController();
  final TextEditingController _environment = TextEditingController();
  final TextEditingController _blueprint = TextEditingController();
  final List<Map<String, String>> _messages = [];
  Map<String, dynamic>? _chat;
  String? _orgId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadEnvironment();
  }

  @override
  void dispose() {
    _message.dispose();
    _conversation.dispose();
    _model.dispose();
    _deployment.dispose();
    _organization.dispose();
    _environment.dispose();
    _blueprint.dispose();
    super.dispose();
  }

  Future<void> _loadEnvironment() async {
    try {
      final auth = AuthProvider.instance;
      await auth.ready;
      final environment =
          await auth.services!.scoped(targetEnvId: widget.envId).sys.get(
                '/v1/env/${widget.envId}',
              );
      _orgId = environment['org_id']?.toString();
      if (_orgId != null && _orgId!.isNotEmpty) {
        final organization = await auth.services!
            .scoped(targetEnvId: widget.envId)
            .sys
            .get('/v1/org/$_orgId');
        _organization.text = organization['slug']?.toString() ?? '';
      }
      _environment.text = environment['slug']?.toString() ?? '';
      _blueprint.text = const JsonEncoder.withIndent('  ').convert({
        'apiVersion': 'sentin8.io/environment/v1',
        'kind': 'EnvironmentBlueprint',
        'target': {
          'deployment': _deployment.text,
          'organization': _organization.text,
          'environment': _environment.text,
        },
      });
      if (mounted) {
        setState(() => _loading = false);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _resume() async {
    final id = _conversation.text.trim();
    if (id.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = AuthProvider.instance;
      final chat =
          await auth.services!.scoped(targetEnvId: widget.envId).command.get(
                '/v1/environment-chats/$id',
              );
      if (!mounted) return;
      setState(() {
        _chat = chat;
        setCommandConversationBridge(chat['id'].toString());
        web.window.localStorage
            .setItem('sentin8.command.conversation_id', chat['id'].toString());
        _hydrateMessages(chat);
      });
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

  Future<void> _start() async {
    if (_busy || _chat != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final blueprint = jsonDecode(_blueprint.text);
      final target = Map<String, dynamic>.from(blueprint['target'] as Map);
      target['deployment'] = _deployment.text.trim();
      target['organization'] = _organization.text.trim();
      target['environment'] = _environment.text.trim();
      blueprint['target'] = target;
      final auth = AuthProvider.instance;
      final chat = await auth.services!
          .scoped(targetEnvId: widget.envId)
          .command
          .post('/v1/environment-chats', body: {
        'title': 'Environment command center',
        'deployment': _deployment.text.trim(),
        'org_id': _orgId,
        'target_env_id': widget.envId,
        'blueprint': blueprint,
      });
      if (!mounted) return;
      setState(() {
        _chat = chat;
        _conversation.text = chat['id'].toString();
        setCommandConversationBridge(chat['id'].toString());
        web.window.localStorage
            .setItem('sentin8.command.conversation_id', chat['id'].toString());
        _hydrateMessages(chat);
      });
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

  Future<void> _send() async {
    final message = _message.text.trim();
    if (message.isEmpty || _busy) {
      return;
    }
    if (_model.text.trim().isEmpty) {
      setState(() => _error = 'A model is required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = AuthProvider.instance;
      final services = auth.services!.scoped(targetEnvId: widget.envId);
      if (_chat == null) {
        final blueprint = jsonDecode(_blueprint.text);
        final target = Map<String, dynamic>.from(blueprint['target'] as Map);
        target['deployment'] = _deployment.text.trim();
        target['organization'] = _organization.text.trim();
        target['environment'] = _environment.text.trim();
        blueprint['target'] = target;
        _chat = await services.command.post('/v1/environment-chats', body: {
          'title': 'Environment command center',
          'deployment': _deployment.text.trim(),
          'org_id': _orgId,
          'target_env_id': widget.envId,
          'blueprint': blueprint,
        });
        _conversation.text = _chat!['id'].toString();
        setCommandConversationBridge(_chat!['id'].toString());
        web.window.localStorage.setItem(
            'sentin8.command.conversation_id', _chat!['id'].toString());
      }
      final turn = await services.command.post(
        '/v1/environment-chats/${_chat!['id']}/turns',
        body: {
          'expected_revision': _chat!['revision'],
          'input': message,
          'model': _model.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        _messages.add({'role': 'operator', 'text': message});
        _messages.add({
          'role': 'assistant',
          'text': turn['explanation']?.toString() ?? ''
        });
        _chat = Map<String, dynamic>.from(turn['chat'] as Map);
        _hydrateMessages(_chat!);
        _message.clear();
      });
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

  void _hydrateMessages(Map<String, dynamic> chat) {
    _messages.clear();
    final stored = chat['messages'];
    if (stored is! List) return;
    for (final item in stored) {
      if (item is! Map) continue;
      final content = item['content'];
      final text =
          content is Map ? content['text']?.toString() : content?.toString();
      if (text != null && text.isNotEmpty) {
        _messages.add({
          'role': item['role'] == 'user' ? 'operator' : 'assistant',
          'text': text,
        });
      }
    }
  }

  Future<void> _plan() async {
    if (_chat == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await AuthProvider.instance.services!
          .scoped(targetEnvId: widget.envId)
          .command
          .post('/v1/environment-change-plans', body: {
        'conversation_id': _chat!['id'],
        'draft_revision': _chat!['revision'],
      });
      if (mounted) {
        setState(() => _error =
            'Plan ${response['id']}\n${const JsonEncoder.withIndent('  ').convert(response['steps'])}');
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
    return Scaffold(
      backgroundColor: Sentin8DesignTokens.obsidianBlack,
      appBar: AppBar(
        backgroundColor: Sentin8DesignTokens.carbonBlack,
        title: const Text('Command Center'),
        actions: [
          IconButton(
            tooltip: 'Review plan',
            onPressed: _busy || _chat == null ? null : _plan,
            icon: const Icon(Icons.playlist_add_check),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final configuration = _configurationPanel();
              final transcript = _conversationPanel();
              return wide
                  ? Row(children: [
                      SizedBox(width: 340, child: configuration),
                      const VerticalDivider(width: 1),
                      Expanded(child: transcript)
                    ])
                  : SingleChildScrollView(
                      child: Column(children: [
                      configuration,
                      const Divider(height: 1),
                      transcript
                    ]));
            }),
    );
  }

  Widget _configurationPanel() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sentin8Spacing.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Session', style: Sentin8Typography.h2),
        const SizedBox(height: Sentin8Spacing.md),
        TextField(
            controller: _conversation,
            decoration: const InputDecoration(labelText: 'Conversation ID')),
        const SizedBox(height: Sentin8Spacing.sm),
        FilledButton.icon(
            onPressed: _busy ? null : _resume,
            icon: const Icon(Icons.restore),
            label: const Text('Resume')),
        const SizedBox(height: Sentin8Spacing.sm),
        FilledButton.icon(
            onPressed: _busy || _chat != null ? null : _start,
            icon: const Icon(Icons.add_comment),
            label: const Text('Start')),
        const SizedBox(height: Sentin8Spacing.lg),
        Text('Target', style: Sentin8Typography.h2),
        const SizedBox(height: Sentin8Spacing.md),
        TextField(
            controller: _deployment,
            decoration: const InputDecoration(labelText: 'Deployment')),
        TextField(
            controller: _organization,
            decoration: const InputDecoration(labelText: 'Organization slug')),
        TextField(
            controller: _environment,
            decoration: const InputDecoration(labelText: 'Environment slug')),
        TextField(
            controller: _model,
            decoration: const InputDecoration(labelText: 'Model')),
        const SizedBox(height: Sentin8Spacing.lg),
        Text('Initial blueprint', style: Sentin8Typography.h2),
        const SizedBox(height: Sentin8Spacing.sm),
        SizedBox(
            height: 220,
            child: TextField(
                controller: _blueprint,
                expands: true,
                maxLines: null,
                decoration: const InputDecoration(alignLabelWithHint: true),
                style: const TextStyle(fontFamily: 'monospace'))),
        if (_error != null) ...[
          const SizedBox(height: Sentin8Spacing.md),
          SelectableText(_error!,
              style: const TextStyle(color: Colors.redAccent)),
        ],
      ]),
    );
  }

  Widget _conversationPanel() {
    final messages = _messages.map((message) => Align(
          alignment: message['role'] == 'operator'
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: Sentin8Spacing.xs),
              padding: const EdgeInsets.all(Sentin8Spacing.md),
              decoration: BoxDecoration(
                color: message['role'] == 'operator'
                    ? Sentin8DesignTokens.royalGold.withValues(alpha: .12)
                    : Sentin8DesignTokens.carbonBlack,
                border: Border.all(
                    color:
                        Sentin8DesignTokens.royalGold.withValues(alpha: .25)),
              ),
              child: SelectableText(message['text'] ?? ''),
            ),
          ),
        ));
    return Column(children: [
      Expanded(
          child: ListView(
              padding: const EdgeInsets.all(Sentin8Spacing.lg),
              children: [
            ...messages,
            if (_chat != null) ...[
              const SizedBox(height: Sentin8Spacing.lg),
              SelectableText('Conversation ${_chat!['id']}'),
              const SizedBox(height: Sentin8Spacing.sm),
              Text('Accepted blueprint · revision ${_chat!['revision']}',
                  style: Sentin8Typography.h2),
              const SizedBox(height: Sentin8Spacing.sm),
              SelectableText(
                  const JsonEncoder.withIndent('  ')
                      .convert(_chat!['blueprint']),
                  style: const TextStyle(fontFamily: 'monospace')),
            ],
          ])),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.all(Sentin8Spacing.md),
        child: Row(children: [
          Expanded(
              child: TextField(
                  controller: _message,
                  enabled: !_busy,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(
                      hintText: 'Describe the environment change'))),
          const SizedBox(width: Sentin8Spacing.sm),
          IconButton.filled(
              tooltip: 'Send',
              onPressed: _busy ? null : _send,
              icon: const Icon(Icons.send)),
        ]),
      ),
    ]);
  }
}
