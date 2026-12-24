import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';
import 'customer_view.dart';
import 'owner_view.dart';
import 'admin_view.dart';
import 'wa_helper.dart';
import 'auth_otp_helper.dart';

Future<Map<String, String>?> _showPinResetDialog(
  BuildContext context,
  String lang,
) async {
  final otpCtrl = TextEditingController();
  final pinCtrl = TextEditingController();
  final isArabic = lang == 'ar';
  final isTurkish = lang == 'tr';
  final title = isArabic
      ? 'استعادة رمز الدخول'
      : isTurkish
      ? 'Giriş PIN’ini Sıfırla'
      : lang == 'fr'
      ? 'Réinitialiser le code'
      : 'Reset access PIN';
  final otpLabel = isArabic
      ? 'رمز التحقق من الإدارة'
      : isTurkish
      ? 'Yönetimden gelen doğrulama kodu'
      : lang == 'fr'
      ? 'Code de vérification fourni par le support'
      : 'Verification code from support';
  final pinLabel = isArabic
      ? 'رمز الدخول الجديد (4-12 أرقام)'
      : isTurkish
      ? 'Yeni PIN (4-12 rakam)'
      : lang == 'fr'
      ? 'Nouveau code (4 à 12 chiffres)'
      : 'New PIN (4-12 digits)';
  final cancelLabel = isArabic
      ? 'إلغاء'
      : isTurkish
      ? 'İptal'
      : lang == 'fr'
      ? 'Annuler'
      : 'Cancel';
  final submitLabel = isArabic
      ? 'تحقق'
      : isTurkish
      ? 'Doğrula'
      : lang == 'fr'
      ? 'Vérifier'
      : 'Verify';

  final result = await showDialog<Map<String, String>>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: otpCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: otpLabel),
          ),
          TextField(
            controller: pinCtrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: pinLabel),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(cancelLabel),
        ),
        ElevatedButton(
          onPressed: () {
            if (RegExp(r'^\d{4,12}$').hasMatch(pinCtrl.text.trim()) &&
                otpCtrl.text.trim().isNotEmpty) {
              Navigator.pop(dialogContext, {
                'otp': otpCtrl.text.trim(),
                'newPin': pinCtrl.text.trim(),
              });
            }
          },
          child: Text(submitLabel),
        ),
      ],
    ),
  );
  otpCtrl.dispose();
  pinCtrl.dispose();
  return result;
}

class RoleScreen extends StatefulWidget {
  final String lang;
  final ValueChanged<String>? onLanguageChanged;
  const RoleScreen({super.key, required this.lang, this.onLanguageChanged});
  @override
  State<RoleScreen> createState() => _RoleScreenState();
}

class _RoleScreenState extends State<RoleScreen> {
  late String currentLang;
  @override
  void initState() {
    super.initState();
    currentLang = widget.lang;
  }

  @override
  void didUpdateWidget(covariant RoleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lang != widget.lang) currentLang = widget.lang;
  }

  String tr(String k) => L.t(currentLang, k);

  Future<void> _changeLang(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_lang', code);
    setState(() => currentLang = code);
    widget.onLanguageChanged?.call(code);
  }

  Future<void> _openAdmin(BuildContext context) async {
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          currentLang == 'ar'
              ? 'دخول الإدارة'
              : currentLang == 'tr'
              ? 'Yönetici Girişi'
              : currentLang == 'fr'
              ? 'Connexion administration'
              : 'Administrator sign in',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: tr('enter_pin')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              currentLang == 'ar'
                  ? 'إلغاء'
                  : currentLang == 'tr'
                  ? 'İptal'
                  : currentLang == 'fr'
                  ? 'Annuler'
                  : 'Cancel',
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                final client = Supabase.instance.client;
                await client.auth.signInWithPassword(
                  email: emailCtrl.text.trim(),
                  password: passwordCtrl.text,
                );
                await client.functions.invoke(
                  'admin-console',
                  body: {'action': 'verify'},
                );
                if (!context.mounted || !dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AdminView(lang: currentLang),
                  ),
                );
              } catch (e) {
                await Supabase.instance.client.auth.signOut();
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('$e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: Text(tr('login_btn')),
          ),
        ],
      ),
    );
    emailCtrl.dispose();
    passwordCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: () => _openAdmin(context),
          child: Text(tr('title')),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Row(
              children: [
                const Icon(Icons.language, size: 20),
                const SizedBox(width: 4),
                Text(
                  currentLang.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            onSelected: _changeLang,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'tr', child: Text('🇹🇷 Türkçe')),
              PopupMenuItem(value: 'ar', child: Text('🇸🇦 العربية')),
              PopupMenuItem(value: 'en', child: Text('🇬🇧 English')),
              PopupMenuItem(value: 'fr', child: Text('🇫🇷 Français')),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFFE6F4FA),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(
                Icons.local_car_wash,
                size: 54,
                color: Color(0xFF0F2C59),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('sub'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F2C59),
              ),
            ),
            const SizedBox(height: 32),
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CustomerAuthScreen(lang: currentLang),
                ),
              ),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0F2C59), Color(0xFF00A8E8)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00A8E8).withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.white24,
                      child: Icon(
                        Icons.directions_car,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        tr('cust'),
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios,
                      color: Colors.white,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => OwnerAuthScreen(lang: currentLang),
                ),
              ),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF0F2C59),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 26,
                      backgroundColor: Color(0xFFE6F4FA),
                      child: Icon(
                        Icons.store,
                        color: Color(0xFF0F2C59),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        tr('owner'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F2C59),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios,
                      color: Color(0xFF0F2C59),
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomerAuthScreen extends StatefulWidget {
  final String lang;
  const CustomerAuthScreen({super.key, required this.lang});
  @override
  State<CustomerAuthScreen> createState() => _CustomerAuthScreenState();
}

class _CustomerAuthScreenState extends State<CustomerAuthScreen> {
  final db = Supabase.instance.client;
  final lPhone = TextEditingController(), lPin = TextEditingController();
  final rPhone = TextEditingController(), rPin = TextEditingController();
  String lCode = '+90', rCode = '+90';
  bool loading = false;
  String tr(String k) => L.t(widget.lang, k);

  Future<void> _syncAndEnter(Map<String, dynamic> u) async {
    final prefs = await SharedPreferences.getInstance();
    final ph = (u['phone'] ?? '').toString();
    await prefs.setString('user_phone', ph);
    await prefs.setString('user_name', (u['full_name'] ?? '').toString());
    await prefs.setString('app_lang', widget.lang);

    final vehs = await db
        .from('vehicles')
        .select()
        .eq('owner_id', u['id'])
        .limit(1);
    if ((vehs as List).isNotEmpty) {
      await prefs.setString(
        'user_plate',
        (vehs.first['plate_number'] ?? '').toString(),
      );
      await prefs.setString(
        'user_model',
        (vehs.first['car_model'] ?? '').toString(),
      );
    }
    final ords = await db
        .from('orders')
        .select(
          'car_wash_id, selected_service, car_type, total_price, car_washes(name)',
        )
        .eq('customer_id', u['id'])
        .order('created_at', ascending: false)
        .limit(1);
    if ((ords as List).isNotEmpty) {
      final lo = ords.first;
      await prefs.setString(
        'last_wash_id',
        (lo['car_wash_id'] ?? '').toString(),
      );
      await prefs.setString(
        'last_wash_name',
        (lo['car_washes']?['name'] ?? '').toString(),
      );
      await prefs.setString(
        'last_srv_name',
        (lo['selected_service'] ?? '').toString(),
      );
      await prefs.setString(
        'last_car_type',
        (lo['car_type'] ?? 'sedan').toString(),
      );
      await prefs.setDouble(
        'last_srv_price',
        (double.tryParse((lo['total_price'] ?? 0).toString()) ?? 0),
      );
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => CustomerView(lang: widget.lang)),
      (r) => false,
    );
  }

  Future<void> _custLogin() async {
    if (lPhone.text.trim().isEmpty || lPin.text.trim().isEmpty) return;
    setState(() => loading = true);
    try {
      final full = WaHelper.formatFull(lCode, lPhone.text);
      final response = await db.functions.invoke(
        'authenticate-pin',
        body: {'role': 'customer', 'phone': full, 'pin': lPin.text.trim()},
      );
      final result = Map<String, dynamic>.from(response.data as Map);
      if (result['ok'] != true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('bad_login')),
              backgroundColor: Colors.red,
            ),
          );
        }
      } else {
        final session = Map<String, dynamic>.from(result['session'] as Map);
        await db.auth.setSession(session['refresh_token'] as String);
        await _syncAndEnter(Map<String, dynamic>.from(result['user'] as Map));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _custRegister() async {
    if (rPhone.text.trim().isEmpty || rPin.text.trim().isEmpty) return;
    setState(() => loading = true);
    try {
      final full = WaHelper.formatFull(rCode, rPhone.text);
      final pin = rPin.text.trim();
      if (!RegExp(r'^\d{4,12}$').hasMatch(pin)) {
        throw const FormatException('PIN must contain 4 to 12 digits.');
      }
      await db.auth.signInWithOtp(phone: full, shouldCreateUser: true);

      if (!mounted) return;
      final otpCtrl = TextEditingController();
      final verified = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dCtx) => AlertDialog(
          title: Text(
            widget.lang == 'ar'
                ? 'تأكيد رقم الهاتف'
                : widget.lang == 'tr'
                ? 'Telefon Onayı'
                : widget.lang == 'fr'
                ? 'Vérifier le téléphone'
                : 'Verify Phone',
          ),
          content: TextField(
            controller: otpCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: widget.lang == 'ar'
                  ? 'رمز التحقق'
                  : widget.lang == 'tr'
                  ? 'Doğrulama kodu'
                  : widget.lang == 'fr'
                  ? 'Code de vérification'
                  : 'Verification code',
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                if (otpCtrl.text.trim().isNotEmpty) Navigator.pop(dCtx, true);
              },
              child: const Text('OK'),
            ),
          ],
        ),
      );
      final otp = otpCtrl.text.trim();
      otpCtrl.dispose();
      if (verified == true) {
        final authResponse = await db.auth.verifyOTP(
          phone: full,
          token: otp,
          type: OtpType.sms,
        );
        if (authResponse.user?.phone != full) {
          throw StateError(
            'Phone verification did not match the requested number.',
          );
        }
        final response = await db.functions.invoke(
          'register-customer',
          body: {
            'phone': full,
            'pin': pin,
            'fullName': '',
            'preferredLanguage': widget.lang,
          },
        );
        final registered = Map<String, dynamic>.from(response.data as Map);
        final loginResponse = await db.functions.invoke(
          'authenticate-pin',
          body: {'role': 'customer', 'phone': full, 'pin': pin},
        );
        final login = Map<String, dynamic>.from(loginResponse.data as Map);
        if (login['ok'] != true) {
          throw StateError('Could not establish the customer session.');
        }
        final session = Map<String, dynamic>.from(login['session'] as Map);
        await db.auth.setSession(session['refresh_token'] as String);
        await _syncAndEnter(
          Map<String, dynamic>.from(registered['user'] as Map),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _custForgotPin() async {
    if (lPhone.text.trim().isEmpty) return;
    final full = WaHelper.formatFull(lCode, lPhone.text);
    setState(() => loading = true);
    try {
      await AuthOtpHelper.sendOtpToAdminAndOpenWa(
        fullPhone: full,
        roleLabel: 'customer',
      );
      if (!mounted) return;
      final reset = await _showPinResetDialog(context, widget.lang);
      if (reset == null) return;
      final verified = await AuthOtpHelper.verifyAndReset(
        fullPhone: full,
        otpCode: reset['otp']!,
        newPin: reset['newPin']!,
        role: 'customer',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              verified ? tr('save') : tr('wrong_pin'),
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: verified ? Colors.green : Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final regTab = widget.lang == 'ar'
        ? 'تسجيل جديد'
        : widget.lang == 'tr'
        ? 'Yeni Kayıt'
        : widget.lang == 'fr'
        ? 'Inscription'
        : 'Register';
    final forgotTxt = widget.lang == 'ar'
        ? 'نسيت كلمة المرور؟'
        : widget.lang == 'tr'
        ? 'Şifremi Unuttum?'
        : widget.lang == 'fr'
        ? 'Mot de passe oublié ?'
        : 'Forgot Password?';
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('cust')),
          bottom: TabBar(
            tabs: [
              Tab(text: tr('login_btn')),
              Tab(text: regTab),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                WaHelper.phoneRow(
                  code: lCode,
                  onCodeChanged: (v) => setState(() => lCode = v),
                  ctrl: lPhone,
                  label: tr('phone'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: lPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('enter_pin'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: loading ? null : _custLogin,
                  child: Text(tr('login_btn')),
                ),
                TextButton(onPressed: _custForgotPin, child: Text(forgotTxt)),
              ],
            ),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                WaHelper.phoneRow(
                  code: rCode,
                  onCodeChanged: (v) => setState(() => rCode = v),
                  ctrl: rPhone,
                  label: tr('phone'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('enter_pin'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: loading ? null : _custRegister,
                  child: Text(regTab),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class OwnerAuthScreen extends StatefulWidget {
  final String lang;
  const OwnerAuthScreen({super.key, required this.lang});
  @override
  State<OwnerAuthScreen> createState() => _OwnerAuthScreenState();
}

class _OwnerAuthScreenState extends State<OwnerAuthScreen> {
  final db = Supabase.instance.client;
  final lPhone = TextEditingController(), lPin = TextEditingController();
  final rName = TextEditingController(),
      rAdr = TextEditingController(),
      rPhone = TextEditingController(),
      rPin = TextEditingController();
  String lCode = '+90', rCode = '+90';
  double? rLat, rLng;
  bool loading = false, gpsDone = false;
  String tr(String k) => L.t(widget.lang, k);

  Future<void> _saveAndEnter(String washId, bool isStaff) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_lang', widget.lang);
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) =>
            OwnerView(lang: widget.lang, washId: washId, isStaff: isStaff),
      ),
      (route) => false,
    );
  }

  Future<void> _login() async {
    if (lPhone.text.isEmpty || lPin.text.isEmpty) return;
    setState(() => loading = true);
    try {
      final full = WaHelper.formatFull(lCode, lPhone.text);
      final response = await db.functions.invoke(
        'authenticate-pin',
        body: {'role': 'owner', 'phone': full, 'pin': lPin.text.trim()},
      );
      final result = Map<String, dynamic>.from(response.data as Map);
      if (result['reason'] == 'inactive') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('sub_expired')),
              backgroundColor: Colors.orange,
            ),
          );
        }
      } else if (result['ok'] == true) {
        final session = Map<String, dynamic>.from(result['session'] as Map);
        await db.auth.setSession(session['refresh_token'] as String);
        await _saveAndEnter(
          result['washId'].toString(),
          result['isStaff'] == true,
        );
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('bad_login')),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _forgotPin() async {
    if (lPhone.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('phone')), backgroundColor: Colors.orange),
      );
      return;
    }
    setState(() => loading = true);
    try {
      final full = WaHelper.formatFull(lCode, lPhone.text);
      await AuthOtpHelper.sendOtpToAdminAndOpenWa(
        fullPhone: full,
        roleLabel: 'owner',
      );
      if (!mounted) return;
      final reset = await _showPinResetDialog(context, widget.lang);
      if (reset != null) {
        final verified = await AuthOtpHelper.verifyAndReset(
          fullPhone: full,
          otpCode: reset['otp']!,
          newPin: reset['newPin']!,
          role: 'owner',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(verified ? tr('save') : tr('wrong_pin')),
              backgroundColor: verified ? Colors.green : Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _getGps() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Location services are disabled.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('Location permission was not granted.');
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        rLat = pos.latitude;
        rLng = pos.longitude;
        gpsDone = true;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('gps_ok'))));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _register() async {
    if (rName.text.trim().isEmpty ||
        rPhone.text.trim().isEmpty ||
        rPin.text.trim().isEmpty ||
        rLat == null ||
        rLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.lang == 'ar'
                ? 'أدخل البيانات وحدد الموقع قبل الإرسال'
                : widget.lang == 'tr'
                ? 'Göndermeden önce bilgileri girip konumu belirleyin'
                : widget.lang == 'fr'
                ? 'Saisissez les informations et la position avant l’envoi'
                : 'Enter the details and capture the location before submitting.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    if (!RegExp(r'^\d{4,12}$').hasMatch(rPin.text.trim())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('wrong_pin')), backgroundColor: Colors.red),
      );
      return;
    }
    setState(() => loading = true);
    try {
      final ph = WaHelper.formatFull(rCode, rPhone.text);
      await db.functions.invoke(
        'register-wash',
        body: {
          'name': rName.text.trim(),
          'address': rAdr.text.trim(),
          'phone': ph,
          'pin': rPin.text.trim(),
          'latitude': rLat,
          'longitude': rLng,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('req_sent')),
            backgroundColor: Colors.green,
          ),
        );
        rName.clear();
        rAdr.clear();
        rPhone.clear();
        rPin.clear();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final forgotTxt = widget.lang == 'ar'
        ? 'نسيت رمز المرور؟ استعادة عبر واتساب'
        : widget.lang == 'tr'
        ? 'Şifremi Unuttum? WhatsApp ile Al'
        : widget.lang == 'fr'
        ? 'PIN oublié ? Récupérer via WhatsApp'
        : 'Forgot PIN? Recover via WhatsApp';
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('owner')),
          bottom: TabBar(
            tabs: [
              Tab(text: tr('login_btn')),
              Tab(text: tr('reg_wash')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                WaHelper.phoneRow(
                  code: lCode,
                  onCodeChanged: (v) => setState(() => lCode = v),
                  ctrl: lPhone,
                  label: tr('phone'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: lPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('enter_pin'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: loading ? null : _login,
                  child: Text(tr('login_btn')),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  icon: const Icon(Icons.lock_reset, color: Color(0xFF0F2C59)),
                  label: Text(
                    forgotTxt,
                    style: const TextStyle(
                      color: Color(0xFF0F2C59),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: loading ? null : _forgotPin,
                ),
              ],
            ),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: rName,
                  decoration: InputDecoration(labelText: tr('wash_name')),
                ),
                TextField(
                  controller: rAdr,
                  decoration: InputDecoration(labelText: tr('wash_adr')),
                ),
                WaHelper.phoneRow(
                  code: rCode,
                  onCodeChanged: (v) => setState(() => rCode = v),
                  ctrl: rPhone,
                  label: tr('phone'),
                ),
                TextField(
                  controller: rPin,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr('pin_lbl')),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: Icon(gpsDone ? Icons.check_circle : Icons.my_location),
                  label: Text(tr('get_gps')),
                  onPressed: _getGps,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: loading ? null : _register,
                  child: Text(tr('send_req')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
