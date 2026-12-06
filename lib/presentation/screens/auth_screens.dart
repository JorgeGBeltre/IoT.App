import 'package:flutter/material.dart';

import '../../application/controllers/auth_controller.dart';
import '../l10n/app_strings.dart';
import '../l10n/presentation_labels.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_crystal_surface.dart';

/// Commercial Login Screen (`plan.md` §7.2 `Inicio de sesión`).
class AuthLoginScreen extends StatefulWidget {
  const AuthLoginScreen({
    super.key,
    required this.authController,
  });

  final AuthController authController;

  @override
  State<AuthLoginScreen> createState() => _AuthLoginScreenState();
}

class _AuthLoginScreenState extends State<AuthLoginScreen> {
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _prefilledFromVault = false;
  String? _localValidationError;

  @override
  void initState() {
    super.initState();
    _applySavedAccountCredentialsIfEmpty();
    widget.authController.addListener(_applySavedAccountCredentialsIfEmpty);
  }

  void _applySavedAccountCredentialsIfEmpty() {
    if (_prefilledFromVault) return;
    final saved = widget.authController.savedAccountCredentials;
    if (saved == null || saved.usernameOrEmail.trim().isEmpty) return;
    _prefilledFromVault = true;
    if (_userCtrl.text.trim().isEmpty) {
      _userCtrl.text = saved.usernameOrEmail;
    }
    if (_passCtrl.text.isEmpty && saved.password.isNotEmpty) {
      _passCtrl.text = saved.password;
    }
  }

  @override
  void dispose() {
    widget.authController.removeListener(_applySavedAccountCredentialsIfEmpty);
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    final lang = UiPreferencesScope.of(context).language;

    if (user.isEmpty || pass.isEmpty) {
      setState(() {
        _localValidationError = lang == AppLanguage.es
            ? 'Ingresa tu correo o usuario y tu contraseña.'
            : 'Enter your email or username and password.';
      });
      return;
    }

    setState(() => _localValidationError = null);
    await widget.authController.login(
      usernameOrEmail: user,
      password: pass,
    );
  }

  Future<void> _openConnectionSettingsDialog() async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _ConnectionSettingsDialog(
        initialUrl: widget.authController.apiBaseUrl,
        es: es,
      ),
    );
    if (saved != null && saved.isNotEmpty) {
      await widget.authController.updateServerBaseUrl(saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        final busy = widget.authController.isBusy;
        final err = _localValidationError ??
            (widget.authController.lastError != null
                ? PresentationLabels.sanitizeUserFacingError(
                    widget.authController.lastError,
                    language: uiPrefs.language,
                  )
                : null);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            actions: <Widget>[
              TextButton(
                onPressed: uiPrefs.toggleLanguage,
                child: Text(uiPrefs.language.code),
              ),
              IconButton(
                tooltip: es ? 'Tema visual' : 'Theme',
                onPressed: uiPrefs.toggleTheme,
                icon: Icon(
                  p.isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
              IconButton(
                tooltip: es ? 'Conexión del servicio' : 'Service connection',
                onPressed: _openConnectionSettingsDialog,
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          body: LiquidCrystalAmbientBackground(
            child: SafeArea(
              child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: p.brandGradient,
                            boxShadow: p.cardShadows,
                          ),
                          child: const Icon(
                            Icons.bolt_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceLg),
                      Text(
                        es ? 'Bienvenido' : 'Welcome',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Text(
                        es
                            ? 'Inicia sesión para controlar tus dispositivos y ubicaciones en tiempo real.'
                            : 'Sign in to control your devices and live locations.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXl),
                      LiquidCrystalSheet(
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusLg),
                        padding: const EdgeInsets.all(AppTokens.spaceXl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            TextField(
                              key: const Key('auth_login_username_field'),
                              controller: _userCtrl,
                              enabled: !busy,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: es
                                    ? 'Correo electrónico o usuario'
                                    : 'Email or username',
                                prefixIcon:
                                    const Icon(Icons.person_outline_rounded),
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            TextField(
                              key: const Key('auth_login_password_field'),
                              controller: _passCtrl,
                              enabled: !busy,
                              obscureText: _obscurePassword,
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: es ? 'Contraseña' : 'Password',
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: <Widget>[
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: Checkbox(
                                    key: const Key(
                                      'auth_remember_credentials_checkbox',
                                    ),
                                    value: widget.authController
                                        .rememberAccountCredentials,
                                    onChanged: busy
                                        ? null
                                        : (v) => widget.authController
                                            .setRememberAccountCredentials(
                                              v ?? true,
                                            ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: busy
                                        ? null
                                        : () => widget.authController
                                            .setRememberAccountCredentials(
                                              !widget.authController
                                                  .rememberAccountCredentials,
                                            ),
                                    child: Text(
                                      es
                                          ? 'Guardar credenciales en este dispositivo'
                                          : 'Save credentials on this device',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: busy
                                    ? null
                                    : () {
                                        widget.authController.clearError();
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                AuthForgotPasswordScreen(
                                              authController:
                                                  widget.authController,
                                            ),
                                          ),
                                        );
                                      },
                                child: Text(
                                  es
                                      ? '¿Olvidaste tu contraseña?'
                                      : 'Forgot password?',
                                ),
                              ),
                            ),
                            if (err != null) ...<Widget>[
                              Container(
                                padding:
                                    const EdgeInsets.all(AppTokens.spaceMd),
                                decoration: BoxDecoration(
                                  color: p.statusDangerTint,
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusSm,
                                  ),
                                ),
                                child: Text(
                                  err,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.statusDanger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppTokens.spaceMd),
                            ],
                            SizedBox(
                              height: 48,
                              child: FilledButton(
                                key: const Key('auth_login_submit_btn'),
                                onPressed: busy ? null : _submit,
                                child: busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        es ? 'Iniciar sesión' : 'Sign In',
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceLg),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            es
                                ? '¿Aún no tienes cuenta?'
                                : "Don't have an account?",
                            style: TextStyle(color: p.textSecondary),
                          ),
                          TextButton(
                            key: const Key('auth_open_register_btn'),
                            onPressed: busy
                                ? null
                                : () {
                                    widget.authController.clearError();
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => AuthRegisterScreen(
                                          authController: widget.authController,
                                        ),
                                      ),
                                    );
                                  },
                            child: Text(es ? 'Crear cuenta' : 'Create account'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Commercial Account Registration Screen (`plan.md` §7.2 `Registro`).
class AuthRegisterScreen extends StatefulWidget {
  const AuthRegisterScreen({
    super.key,
    required this.authController,
  });

  final AuthController authController;

  @override
  State<AuthRegisterScreen> createState() => _AuthRegisterScreenState();
}

class _AuthRegisterScreenState extends State<AuthRegisterScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _homeNameCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _homeNameCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;

    if (name.isEmpty || !email.contains('@')) {
      setState(() {
        _validationError = es
            ? 'Ingresa tu nombre completo y un correo válido.'
            : 'Enter your full name and a valid email address.';
      });
      return;
    }
    if (pass.length < 10) {
      setState(() {
        _validationError = es
            ? 'La contraseña debe tener al menos 10 caracteres.'
            : 'Password must be at least 10 characters long.';
      });
      return;
    }

    setState(() => _validationError = null);
    final res = await widget.authController.register(
      fullName: name,
      email: email,
      password: pass,
      organizationName: _homeNameCtrl.text.trim().isEmpty
          ? null
          : _homeNameCtrl.text.trim(),
    );
    if (res.isOk && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        final busy = widget.authController.isBusy;
        final err = _validationError ??
            (widget.authController.lastError != null
                ? PresentationLabels.sanitizeUserFacingError(
                    widget.authController.lastError,
                    language: uiPrefs.language,
                  )
                : null);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(es ? 'Crear cuenta' : 'Create Account'),
          ),
          body: LiquidCrystalAmbientBackground(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: LiquidCrystalSheet(
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  padding: const EdgeInsets.all(AppTokens.spaceXl),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      key: const Key('auth_register_name_field'),
                      controller: _nameCtrl,
                      enabled: !busy,
                      decoration: InputDecoration(
                        labelText: es ? 'Nombre completo' : 'Full name',
                        prefixIcon: const Icon(Icons.badge_outlined),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      key: const Key('auth_register_email_field'),
                      controller: _emailCtrl,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: es ? 'Correo electrónico' : 'Email address',
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      controller: _homeNameCtrl,
                      enabled: !busy,
                      decoration: InputDecoration(
                        labelText: es
                            ? 'Nombre de tu hogar o empresa (opcional)'
                            : 'Home or organization name (optional)',
                        prefixIcon: const Icon(Icons.home_work_outlined),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextField(
                      key: const Key('auth_register_password_field'),
                      controller: _passCtrl,
                      enabled: !busy,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: es
                            ? 'Contraseña (mínimo 10 caracteres)'
                            : 'Password (min 10 characters)',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    if (err != null) ...<Widget>[
                      Container(
                        padding: const EdgeInsets.all(AppTokens.spaceMd),
                        decoration: BoxDecoration(
                          color: p.statusDangerTint,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusSm),
                        ),
                        child: Text(
                          err,
                          style: TextStyle(
                            fontSize: 13,
                            color: p.statusDanger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                    ],
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const Key('auth_register_submit_btn'),
                        onPressed: busy ? null : _submit,
                        child: busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(es ? 'Registrarme' : 'Sign Up'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Commercial Password Recovery Screen (`plan.md` §7.2 `Recuperación de contraseña`).
class AuthForgotPasswordScreen extends StatefulWidget {
  const AuthForgotPasswordScreen({
    super.key,
    required this.authController,
  });

  final AuthController authController;

  @override
  State<AuthForgotPasswordScreen> createState() =>
      _AuthForgotPasswordScreenState();
}

class _AuthForgotPasswordScreenState extends State<AuthForgotPasswordScreen> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPassCtrl = TextEditingController();
  bool _codeRequested = false;
  String? _statusBanner;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) return;
    final res = await widget.authController.requestPasswordRecovery(email);
    res.fold(
      onOk: (msg) => setState(() {
        _codeRequested = true;
        _statusBanner = msg;
      }),
      onErr: (_) {},
    );
  }

  Future<void> _confirmReset() async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final res = await widget.authController.confirmPasswordReset(
      email: _emailCtrl.text.trim(),
      otpCode: _otpCtrl.text.trim(),
      newPassword: _newPassCtrl.text,
    );
    if (res.isOk && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            es
                ? 'Contraseña actualizada. Ahora puedes iniciar sesión.'
                : 'Password updated. You can now sign in.',
          ),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        final busy = widget.authController.isBusy;
        final err = widget.authController.lastError != null
            ? PresentationLabels.sanitizeUserFacingError(
                widget.authController.lastError,
                language: uiPrefs.language,
              )
            : null;

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(es ? 'Recuperar acceso' : 'Recover Access'),
          ),
          body: LiquidCrystalAmbientBackground(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: LiquidCrystalSheet(
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  padding: const EdgeInsets.all(AppTokens.spaceXl),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      es
                          ? 'Te enviaremos un código temporal a tu correo para definir una nueva contraseña.'
                          : 'We will send a verification code to your email so you can set a new password.',
                      style: TextStyle(color: p.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    TextField(
                      controller: _emailCtrl,
                      enabled: !busy && !_codeRequested,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: es ? 'Correo electrónico' : 'Email address',
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                    ),
                    if (_codeRequested) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        controller: _otpCtrl,
                        enabled: !busy,
                        decoration: InputDecoration(
                          labelText: es
                              ? 'Código de verificación'
                              : 'Verification code',
                          prefixIcon: const Icon(Icons.pin_outlined),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        controller: _newPassCtrl,
                        enabled: !busy,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: es ? 'Nueva contraseña' : 'New password',
                          prefixIcon: const Icon(Icons.lock_reset_rounded),
                        ),
                      ),
                    ],
                    if (_statusBanner != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        _statusBanner!,
                        style: TextStyle(
                          color: p.statusOnline,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (err != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        err,
                        style: TextStyle(
                          color: p.statusDanger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppTokens.spaceXl),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: busy
                            ? null
                            : (_codeRequested ? _confirmReset : _sendCode),
                        child: Text(
                          _codeRequested
                              ? (es
                                  ? 'Actualizar contraseña'
                                  : 'Update Password')
                              : (es ? 'Enviar código' : 'Send Code'),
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
      },
    );
  }
}

class _ConnectionSettingsDialog extends StatefulWidget {
  const _ConnectionSettingsDialog({
    required this.initialUrl,
    required this.es,
  });

  final String initialUrl;
  final bool es;

  @override
  State<_ConnectionSettingsDialog> createState() =>
      _ConnectionSettingsDialogState();
}

class _ConnectionSettingsDialogState extends State<_ConnectionSettingsDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final es = widget.es;
    return AlertDialog(
      title: Text(es ? 'Dirección del servicio' : 'Service Address'),
      content: TextField(
        controller: _ctrl,
        decoration: InputDecoration(
          labelText: es ? 'URL del servidor' : 'Server URL',
          hintText: 'https://mi-servidor.ejemplo.com',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(es ? 'Cancelar' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: Text(es ? 'Guardar' : 'Save'),
        ),
      ],
    );
  }
}

/// Mandatory temporary-password rotation screen (`mustChangePassword == true`).
class AuthForcePasswordChangeScreen extends StatefulWidget {
  const AuthForcePasswordChangeScreen({
    super.key,
    required this.authController,
  });

  final AuthController authController;

  @override
  State<AuthForcePasswordChangeScreen> createState() =>
      _AuthForcePasswordChangeScreenState();
}

class _AuthForcePasswordChangeScreenState
    extends State<AuthForcePasswordChangeScreen> {
  late final TextEditingController _currentPassCtrl;
  final TextEditingController _newPassCtrl = TextEditingController();
  final TextEditingController _confirmPassCtrl = TextEditingController();
  bool _obscureNew = true;
  String? _localValidationError;

  @override
  void initState() {
    super.initState();
    _currentPassCtrl = TextEditingController(
      text: widget.authController.pendingCurrentPassword ?? '',
    );
  }

  @override
  void dispose() {
    _currentPassCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final es = UiPreferencesScope.of(context).strings.isEs;
    final currentPass = _currentPassCtrl.text;
    final nextPass = _newPassCtrl.text;
    final confirmPass = _confirmPassCtrl.text;

    if (currentPass.isEmpty || nextPass.length < 10) {
      setState(() {
        _localValidationError = es
            ? 'La nueva contraseña debe tener al menos 10 caracteres.'
            : 'New password must be at least 10 characters long.';
      });
      return;
    }
    if (nextPass != confirmPass) {
      setState(() {
        _localValidationError = es
            ? 'Las contraseñas nuevas no coinciden.'
            : 'New passwords do not match.';
      });
      return;
    }
    if (nextPass == currentPass) {
      setState(() {
        _localValidationError = es
            ? 'Elige una contraseña distinta a la temporal.'
            : 'Choose a password different from the temporary password.';
      });
      return;
    }

    setState(() => _localValidationError = null);
    await widget.authController.completeTemporaryPasswordChange(
      currentPassword: currentPass,
      newPassword: nextPass,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final uiPrefs = UiPreferencesScope.of(context);
    final es = uiPrefs.strings.isEs;

    return ListenableBuilder(
      listenable: widget.authController,
      builder: (context, _) {
        final busy = widget.authController.isBusy;
        final err = _localValidationError ??
            (widget.authController.lastError != null
                ? PresentationLabels.sanitizeUserFacingError(
                    widget.authController.lastError,
                    language: uiPrefs.language,
                  )
                : null);

        return Scaffold(
          backgroundColor: p.pageBg,
          appBar: AppBar(
            title: Text(
              es ? 'Actualizar contraseña temporal' : 'Update Temporary Password',
            ),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed:
                  busy ? null : widget.authController.cancelTemporaryPasswordChange,
            ),
          ),
          body: LiquidCrystalAmbientBackground(
            child: SafeArea(
              child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: LiquidCrystalSheet(
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    padding: const EdgeInsets.all(AppTokens.spaceXl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          es
                              ? 'Por seguridad, debes cambiar tu contraseña temporal antes de continuar.'
                              : 'For security, you must change your temporary password before continuing.',
                          style: TextStyle(color: p.textSecondary, height: 1.4),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),
                        TextField(
                          key: const Key('auth_temp_current_password_field'),
                          controller: _currentPassCtrl,
                          enabled: !busy,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText:
                                es ? 'Contraseña temporal' : 'Temporary password',
                            prefixIcon: const Icon(Icons.key_rounded),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        TextField(
                          key: const Key('auth_temp_new_password_field'),
                          controller: _newPassCtrl,
                          enabled: !busy,
                          obscureText: _obscureNew,
                          decoration: InputDecoration(
                            labelText: es
                                ? 'Nueva contraseña (mínimo 10 caracteres)'
                                : 'New password (min 10 characters)',
                            prefixIcon: const Icon(Icons.lock_reset_rounded),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _obscureNew = !_obscureNew),
                              icon: Icon(
                                _obscureNew
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        TextField(
                          key: const Key('auth_temp_confirm_password_field'),
                          controller: _confirmPassCtrl,
                          enabled: !busy,
                          obscureText: _obscureNew,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: es
                                ? 'Confirmar nueva contraseña'
                                : 'Confirm new password',
                            prefixIcon: const Icon(Icons.check_circle_outline),
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceLg),
                        if (err != null) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.all(AppTokens.spaceMd),
                            decoration: BoxDecoration(
                              color: p.statusDangerTint,
                              borderRadius:
                                  BorderRadius.circular(AppTokens.radiusSm),
                            ),
                            child: Text(
                              err,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.statusDanger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                        ],
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            key: const Key('auth_temp_submit_btn'),
                            onPressed: busy ? null : _submit,
                            child: busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    es
                                        ? 'Guardar y continuar'
                                        : 'Save & Continue',
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}
