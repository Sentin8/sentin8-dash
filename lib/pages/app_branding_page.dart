// SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
// SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
// SPDX-FileCopyrightText: Copyright Contributors to the Sentin8:Dash
// SPDX-License-Identifier: Apache-2.0

// App-scope branding - the third branding tier (org -> env -> app).
//
// Route: #/branding?env={envId}&app={appId}
//
// An app scope keys on an OAuth `client_id` (the client an installed app
// instance authenticates as). The editor lists the env's OAuth clients
// (auth's `/v1/admin/oauth-clients`) and reads/writes the app-branding row
// through sys (`/v1/env/{envId}/applications/{appId}/branding`). The hosted
// Auth UI then serves the merged result from that same row
// (sentin8-sys DESIGN §3.1).

import 'package:flutter/material.dart';

import '../theme.dart';
import '../auth_provider.dart';
import 'nav_shell.dart';

/// App-scope branding editor - brand a single OAuth client.
class AppBrandingPage extends StatelessWidget {
  final String orgId;
  final String envId;
  final String appId;

  const AppBrandingPage({
    super.key,
    required this.orgId,
    required this.envId,
    this.appId = '',
  });

  @override
  Widget build(BuildContext context) {
    return DashShell(
      orgId: orgId,
      envId: envId,
      title: 'Application Branding',
      child: _AppBrandingForm(orgId: orgId, envId: envId, initialAppId: appId),
    );
  }
}

/// One OAuth client the env has registered (id + display name).
class _ClientChoice {
  final String id;
  final String name;
  const _ClientChoice(this.id, this.name);
}

class _AppBrandingForm extends StatefulWidget {
  final String orgId;
  final String envId;
  final String initialAppId;
  const _AppBrandingForm({
    required this.orgId,
    required this.envId,
    required this.initialAppId,
  });

  @override
  State<_AppBrandingForm> createState() => _AppBrandingFormState();
}

class _AppBrandingFormState extends State<_AppBrandingForm> {
  final _logoUrlCtrl = TextEditingController();
  final _logoIconUrlCtrl = TextEditingController();
  final _logoUrlLightCtrl = TextEditingController();
  final _logoIconUrlLightCtrl = TextEditingController();
  final _primaryColorCtrl = TextEditingController();
  final _accentColorCtrl = TextEditingController();
  final _fontFamilyCtrl = TextEditingController();
  final _fontUrlCtrl = TextEditingController();
  final _customCssCtrl = TextEditingController();
  final _signInTextCtrl = TextEditingController();

  List<_ClientChoice> _clients = const [];
  String _selected = '';
  String _themeMode = '';
  bool _loading = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialAppId;
    _loadClients();
  }

  @override
  void dispose() {
    _logoUrlCtrl.dispose();
    _logoIconUrlCtrl.dispose();
    _logoUrlLightCtrl.dispose();
    _logoIconUrlLightCtrl.dispose();
    _primaryColorCtrl.dispose();
    _accentColorCtrl.dispose();
    _fontFamilyCtrl.dispose();
    _fontUrlCtrl.dispose();
    _customCssCtrl.dispose();
    _signInTextCtrl.dispose();
    super.dispose();
  }

  /// The env's OAuth clients come from auth's admin API (the client row the
  /// scope keys on lives there).
  Future<void> _loadClients() async {
    try {
      final res = await AuthProvider.instance.services!
          .scoped(targetEnvId: widget.envId)
          .auth
          .get('/v1/admin/oauth-clients');
      final rows = (res['clients'] as List?) ?? const [];
      _clients = rows
          .whereType<Map<String, dynamic>>()
          .map((c) => _ClientChoice(
                (c['client_id'] as String?) ?? '',
                (c['client_name'] as String?) ?? '',
              ))
          .where((c) => c.id.isNotEmpty)
          .toList();
      if (_selected.isEmpty && _clients.isNotEmpty) {
        _selected = _clients.first.id;
      }
    } catch (_) {
      // A client-list failure leaves the picker empty; the URL `app=`
      // param can still select a known client id directly.
    }
    if (_selected.isNotEmpty) {
      await _loadBranding();
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadBranding() async {
    try {
      final res = await AuthProvider.instance.services!
          .scoped(targetEnvId: widget.envId)
          .sys
          .get('/v1/env/${widget.envId}/applications/$_selected/branding');
      if (!mounted) return;
      _logoUrlCtrl.text = res['logo_url'] as String? ?? '';
      _logoIconUrlCtrl.text = res['logo_icon_url'] as String? ?? '';
      _logoUrlLightCtrl.text = res['logo_url_light'] as String? ?? '';
      _logoIconUrlLightCtrl.text = res['logo_icon_url_light'] as String? ?? '';
      _primaryColorCtrl.text = res['primary_color'] as String? ?? '';
      _accentColorCtrl.text = res['accent_color'] as String? ?? '';
      _fontFamilyCtrl.text = res['font_family'] as String? ?? '';
      _fontUrlCtrl.text = res['font_url'] as String? ?? '';
      _customCssCtrl.text = res['custom_css'] as String? ?? '';
      _signInTextCtrl.text = res['sign_in_text'] as String? ?? '';
      _themeMode = res['theme_mode'] as String? ?? '';
      setState(() => _loading = false);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_selected.isEmpty) {
      setState(() => _message = 'Select an application first.');
      return;
    }
    setState(() => _message = 'Saving…');
    try {
      await AuthProvider.instance.services!
          .scoped(targetEnvId: widget.envId)
          .sys
          .put('/v1/env/${widget.envId}/applications/$_selected/branding',
              body: {
            'logo_url': _logoUrlCtrl.text,
            'logo_icon_url': _logoIconUrlCtrl.text,
            'logo_url_light': _logoUrlLightCtrl.text,
            'logo_icon_url_light': _logoIconUrlLightCtrl.text,
            'primary_color': _primaryColorCtrl.text,
            'accent_color': _accentColorCtrl.text,
            'font_family': _fontFamilyCtrl.text,
            'font_url': _fontUrlCtrl.text,
            'theme_mode': _themeMode,
            'custom_css': _customCssCtrl.text,
            'sign_in_text': _signInTextCtrl.text,
          });
      if (mounted) setState(() => _message = 'Saved');
    } catch (e) {
      if (mounted) setState(() => _message = 'Error: $e');
    }
  }

  Future<void> _clear() async {
    if (_selected.isEmpty) return;
    setState(() => _message = 'Clearing…');
    try {
      await AuthProvider.instance.services!
          .scoped(targetEnvId: widget.envId)
          .sys
          .delete('/v1/env/${widget.envId}/applications/$_selected/branding');
      if (!mounted) return;
      _logoUrlCtrl.clear();
      _logoIconUrlCtrl.clear();
      _logoUrlLightCtrl.clear();
      _logoIconUrlLightCtrl.clear();
      _primaryColorCtrl.clear();
      _accentColorCtrl.clear();
      _fontFamilyCtrl.clear();
      _fontUrlCtrl.clear();
      _customCssCtrl.clear();
      _signInTextCtrl.clear();
      setState(() {
        _themeMode = '';
        _message = 'Cleared - the app falls back to env -> org branding.';
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: Sentin8Colors.royalGold));
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sentin8Spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Application Branding', style: Sentin8Text.h1),
          const SizedBox(height: Sentin8Spacing.sm),
          Text(
            'Branding for a single OAuth client. Fields set here override the '
            'environment, which overrides the organization.',
            style: Sentin8Text.bodySecondary,
          ),
          const SizedBox(height: Sentin8Spacing.lg),
          if (_clients.isEmpty)
            Text(
              'No OAuth clients found for this environment. Register an '
              'application first.',
              style: Sentin8Text.body,
            )
          else
            SizedBox(
              width: 500,
              child: DropdownButtonFormField<String>(
                value: _selected.isEmpty ? null : _selected,
                decoration:
                    const InputDecoration(labelText: 'Application (client)'),
                items: _clients
                    .map((c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name.isEmpty
                              ? c.id
                              : '${c.name} (${c.id})'),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _selected = v;
                    _loading = true;
                  });
                  _loadBranding();
                },
              ),
            ),
          const SizedBox(height: Sentin8Spacing.lg),
          if (_selected.isNotEmpty) ...[
            _field('Logo URL', _logoUrlCtrl, 'https://...'),
            _field('Logo Icon URL', _logoIconUrlCtrl, 'https://...'),
            _field('Logo URL (Light Theme)', _logoUrlLightCtrl,
                'https://... (empty = dark-theme logo)'),
            _field('Logo Icon URL (Light Theme)', _logoIconUrlLightCtrl,
                'https://... (empty = dark-theme icon)'),
            _field('Primary Color', _primaryColorCtrl, '#D4AF37'),
            _field('Accent Color', _accentColorCtrl, '#E6C878'),
            _field('Font Family', _fontFamilyCtrl, 'MuseoModerno'),
            _field('Font File URL', _fontUrlCtrl,
                'https://... (served same-origin by the sign-in page)'),
            _field('Sign-In Tagline', _signInTextCtrl, 'Sign in to our app'),
            SizedBox(
              width: 300,
              child: DropdownButtonFormField<String>(
                value: _themeMode,
                decoration: const InputDecoration(labelText: 'Theme Mode'),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Inherit')),
                  DropdownMenuItem(value: 'light', child: Text('Light')),
                  DropdownMenuItem(value: 'dark', child: Text('Dark')),
                ],
                onChanged: (v) => setState(() => _themeMode = v ?? ''),
              ),
            ),
            const SizedBox(height: Sentin8Spacing.md),
            SizedBox(
              width: 600,
              child: TextField(
                controller: _customCssCtrl,
                decoration: const InputDecoration(
                  labelText: 'Custom CSS',
                  hintText: '/* host-document overrides, CSP-governed */',
                  border: OutlineInputBorder(),
                ),
                maxLines: 5,
              ),
            ),
            const SizedBox(height: Sentin8Spacing.lg),
            Row(
              children: [
                FilledButton(onPressed: _save, child: const Text('Save')),
                const SizedBox(width: Sentin8Spacing.md),
                OutlinedButton(
                  onPressed: _clear,
                  child: const Text('Clear app branding'),
                ),
              ],
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: Sentin8Spacing.sm),
            Text(_message!,
                style: const TextStyle(color: Sentin8Colors.successGold)),
          ],
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Sentin8Spacing.md),
      child: SizedBox(
        width: 500,
        child: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
    );
  }
}
