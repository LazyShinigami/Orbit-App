import 'dart:math';

import 'package:flutter/material.dart';

import '../models/vault_entry.dart';
import '../theme/app_theme.dart';

class SavePasswordScreen extends StatefulWidget {
  const SavePasswordScreen({super.key, this.initialEntry});

  final VaultEntry? initialEntry;

  @override
  State<SavePasswordScreen> createState() => _SavePasswordScreenState();
}

class _SavePasswordScreenState extends State<SavePasswordScreen> {
  static const _passwordColors = [
    0xFF63D6C8,
    0xFFAA96FF,
    0xFFFF9C7A,
    0xFFF0C56B,
    0xFF70B7F5,
    0xFFF17DB2,
    0xFF9CCC65,
    0xFF40C4FF,
  ];
  final _form = GlobalKey<FormState>();
  late final TextEditingController _site;
  late final TextEditingController _username;
  late final TextEditingController _password;
  bool _obscure = true;

  bool get _editing => widget.initialEntry != null;

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    _site = TextEditingController(text: entry?.title ?? '');
    _username = TextEditingController(text: entry?.username ?? '');
    _password = TextEditingController(text: entry?.password ?? '');
  }

  @override
  void dispose() {
    _site.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final title = _site.text.trim();
    final old = widget.initialEntry;
    Navigator.pop(
      context,
      VaultEntry(
        id: old?.id,
        title: title,
        username: _username.text.trim(),
        password: _password.text,
        category: old?.category ?? 'Personal',
        icon: title.isEmpty ? '?' : title.characters.first.toUpperCase(),
        color:
            old?.color ??
            _passwordColors[Random.secure().nextInt(_passwordColors.length)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _editing ? 'Edit password' : 'Add to your vault',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      leading: IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Container(
              height: 120,
              decoration: BoxDecoration(
                color: AppTheme.surfaceRaised,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 34,
                    color: AppTheme.teal,
                  ),
                  SizedBox(height: 9),
                  Text(
                    'A safe place for every sign in',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 23),
            const Text(
              'Website or app',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _site,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'e.g. Instagram'),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Enter a website or app name'
                  : null,
            ),
            const SizedBox(height: 17),
            const Text(
              'Username, email or phone',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _username,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'name@example.com'),
            ),
            const SizedBox(height: 17),
            const Text(
              'Password',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: 'Enter password',
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (v) =>
                  v == null || v.isEmpty ? 'Enter a password' : null,
            ),
            const SizedBox(height: 20),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.cloud_done_outlined, color: AppTheme.teal, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Synced to your private Firebase account.',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.teal,
                  foregroundColor: const Color(0xFF171425),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  _editing ? 'Save changes' : 'Save password',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
