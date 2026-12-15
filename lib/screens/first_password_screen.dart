import 'package:flutter/material.dart';

import '../models/vault_entry.dart';
import '../theme/app_theme.dart';

typedef SaveFirstPassword = Future<void> Function(VaultEntry entry);

class FirstPasswordScreen extends StatefulWidget {
  const FirstPasswordScreen({
    super.key,
    required this.email,
    required this.onSave,
    this.openFormOnLaunch = false,
  });

  final String email;
  final SaveFirstPassword onSave;
  final bool openFormOnLaunch;

  @override
  State<FirstPasswordScreen> createState() => _FirstPasswordScreenState();
}

class _FirstPasswordScreenState extends State<FirstPasswordScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.openFormOnLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openForm(context);
      });
    }
  }

  static const _platforms = <_PlatformInfo>[
    _PlatformInfo('Google', 'google.com', 0xFF8F7BFF),
    _PlatformInfo('YouTube', 'youtube.com', 0xFFFF5C72),
    _PlatformInfo('Instagram', 'instagram.com', 0xFFE873B7),
    _PlatformInfo('Facebook', 'facebook.com', 0xFF6FAAFF),
    _PlatformInfo('Netflix', 'netflix.com', 0xFFE85C70),
  ];

  Future<void> _openForm(BuildContext context, {String platform = ''}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _FirstPasswordForm(initialPlatform: platform, onSave: widget.onSave),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceRaised,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 16,
                            offset: Offset(0, 7),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: AppTheme.teal,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Text(
                      'ORBIT VAULT',
                      style: TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                        fontSize: 11,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      '01 / 01',
                      style: TextStyle(color: AppTheme.muted, fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 37),
                const Text(
                  'Let’s add a password',
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontSize: 28,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Start your vault with an account for ${widget.email.isEmpty ? 'you' : widget.email}.',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                ),
                const SizedBox(height: 30),
                const Text(
                  'Add your own',
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                CustomPaint(
                  painter: _DottedBorderPainter(),
                  child: Material(
                    color: AppTheme.surface.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(19),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(19),
                      onTap: () => _openForm(context),
                      child: const SizedBox(
                        height: 82,
                        width: double.infinity,
                        child: Center(
                          child: CircleAvatar(
                            radius: 19,
                            backgroundColor: Color(0xFF302A4A),
                            child: Icon(
                              Icons.add,
                              color: AppTheme.teal,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 23),
                const Row(
                  children: [
                    Expanded(child: Divider(color: AppTheme.line)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 13),
                      child: Text(
                        'or',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                      ),
                    ),
                    Expanded(child: Divider(color: AppTheme.line)),
                  ],
                ),
                const SizedBox(height: 21),
                const Text(
                  'Select a platform',
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _platforms.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    crossAxisSpacing: 30,
                    mainAxisSpacing: 30,
                    childAspectRatio: .70,
                  ),
                  itemBuilder: (context, index) {
                    final platform = _platforms[index];
                    final tilt = [-.035, .025, -.018, .032, -.027][index];
                    return Transform.rotate(
                      angle: tilt,
                      child: Material(
                        color: AppTheme.surfaceRaised,
                        borderRadius: BorderRadius.circular(17),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(17),
                          onTap: () =>
                              _openForm(context, platform: platform.name),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(3, 10, 3, 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(17),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(platform.color).withValues(alpha: .23),
                                  AppTheme.surfaceRaised,
                                ],
                              ),
                              border: Border.all(
                                color: Color(
                                  platform.color,
                                ).withValues(alpha: .35),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Color(
                                    platform.color,
                                  ).withValues(alpha: .16),
                                  blurRadius: 17,
                                  offset: const Offset(0, 8),
                                ),
                                const BoxShadow(
                                  color: Color(0x9905060D),
                                  blurRadius: 8,
                                  offset: Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: Center(
                                    child: _PlatformLogo(platform: platform),
                                  ),
                                ),
                                Text(
                                  platform.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: AppTheme.ink,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      color: AppTheme.muted,
                      size: 13,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Your vault begins with one saved password.',
                      style: TextStyle(color: AppTheme.muted, fontSize: 10),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _FirstPasswordForm extends StatefulWidget {
  const _FirstPasswordForm({
    required this.initialPlatform,
    required this.onSave,
  });
  final String initialPlatform;
  final SaveFirstPassword onSave;

  @override
  State<_FirstPasswordForm> createState() => _FirstPasswordFormState();
}

class _FirstPasswordFormState extends State<_FirstPasswordForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _platform;
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _platform = TextEditingController(text: widget.initialPlatform);
  }

  @override
  void dispose() {
    _platform.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final title = _platform.text.trim();
    final entry = VaultEntry(
      title: title,
      username: _username.text.trim(),
      password: _password.text,
      category: 'Personal',
      icon: title.characters.first.toUpperCase(),
      color: 0xFFAA96FF,
    );
    try {
      await widget.onSave(entry);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'Could not save this password. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(21, 12, 21, 22),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.line,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 21),
                Text(
                  widget.initialPlatform.isEmpty
                      ? 'Add your own password'
                      : 'Add ${widget.initialPlatform}',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _platform,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Platform'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a platform name'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _username,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email, username, or phone number',
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (value) => value == null || value.isEmpty
                      ? 'Enter a password'
                      : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8495),
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.teal,
                      foregroundColor: const Color(0xFF171425),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF171425),
                            ),
                          )
                        : const Text(
                            'Save and open my vault',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _PlatformLogo extends StatelessWidget {
  const _PlatformLogo({required this.platform});
  final _PlatformInfo platform;

  @override
  Widget build(BuildContext context) => Image.network(
    'https://www.google.com/s2/favicons?domain=${platform.domain}&sz=128',
    width: 25,
    height: 25,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) =>
        Icon(Icons.language_rounded, size: 24, color: Color(platform.color)),
  );
}

class _PlatformInfo {
  const _PlatformInfo(this.name, this.domain, this.color);
  final String name;
  final String domain;
  final int color;
}

class _DottedBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.line
      ..style = PaintingStyle.fill;
    const radius = 1.3;
    const gap = 10.0;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(19));
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics();
    for (final metric in metrics) {
      for (var distance = 0.0; distance < metric.length; distance += gap) {
        canvas.drawCircle(
          metric.getTangentForOffset(distance)!.position,
          radius,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
