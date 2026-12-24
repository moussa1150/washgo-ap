import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';
import 'session_helper.dart';
import 'screens.dart';
import 'storage_helper.dart';
import 'owner_offers.dart';
import 'owner_complaints.dart';

class OwnerSettingsTab extends StatefulWidget {
  final String lang, washId;
  const OwnerSettingsTab({super.key, required this.lang, required this.washId});
  @override
  State<OwnerSettingsTab> createState() => _OwnerSettingsTabState();
}

class _OwnerSettingsTabState extends State<OwnerSettingsTab> {
  final db = Supabase.instance.client;
  final loyaltyCtrl = TextEditingController(),
      hoursCtrl = TextEditingController(),
      loyaltyWashesCtrl = TextEditingController(text: '5');
  bool isBusy = false, autoAccept = false, isOpen = true, saving = false;
  bool loadingSettings = true;
  String? settingsError;
  String? logoUrl;
  List<Map<String, dynamic>> services = [];
  Map<String, dynamic> perms = {
    'reg': true,
    'ord': true,
    'prices': true,
    'rep': false,
    'offers': false,
    'complaints': false,
  };
  String tr(String k) => L.t(widget.lang, k);

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    loyaltyCtrl.dispose();
    hoursCtrl.dispose();
    loyaltyWashesCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePins() async {
    final currentPinCtrl = TextEditingController();
    final ownerPinCtrl = TextEditingController();
    final staffPinCtrl = TextEditingController();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('change_pin')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentPinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('enter_pin')),
            ),
            TextField(
              controller: ownerPinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('change_pin')),
            ),
            TextField(
              controller: staffPinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('staff_pin')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              widget.lang == 'ar'
                  ? 'إلغاء'
                  : widget.lang == 'tr'
                  ? 'İptal'
                  : widget.lang == 'fr'
                  ? 'Annuler'
                  : 'Cancel',
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, {
                'currentPin': currentPinCtrl.text.trim(),
                'ownerPin': ownerPinCtrl.text.trim(),
                'staffPin': staffPinCtrl.text.trim(),
              });
            },
            child: Text(tr('save')),
          ),
        ],
      ),
    );
    currentPinCtrl.dispose();
    ownerPinCtrl.dispose();
    staffPinCtrl.dispose();
    if (result == null) return;

    final ownerPin = result['ownerPin']!;
    final staffPin = result['staffPin']!;
    if ((ownerPin.isEmpty && staffPin.isEmpty) ||
        (ownerPin.isNotEmpty && !RegExp(r'^\d{4,12}$').hasMatch(ownerPin)) ||
        (staffPin.isNotEmpty && !RegExp(r'^\d{4,12}$').hasMatch(staffPin))) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.lang == 'ar'
                  ? 'أدخل رمزاً جديداً من 4 إلى 12 رقماً'
                  : widget.lang == 'tr'
                  ? '4-12 rakamlı yeni PIN girin'
                  : widget.lang == 'fr'
                  ? 'Saisissez un nouveau code de 4 à 12 chiffres'
                  : 'Enter a new 4-12 digit PIN',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    try {
      await db.functions.invoke(
        'change-owner-pins',
        body: {
          'washId': widget.washId,
          'currentPin': result['currentPin'],
          if (ownerPin.isNotEmpty) 'ownerPin': ownerPin,
          if (staffPin.isNotEmpty) 'staffPin': staffPin,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('save')), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loadSettings() async {
    setState(() {
      loadingSettings = true;
      settingsError = null;
    });
    try {
      final res = await db
          .from('car_washes')
          .select(
            'services_json, staff_perms, is_busy, auto_accept_orders, is_open, logo_url, loyalty_offer, loyalty_target, working_hours',
          )
          .eq('id', widget.washId)
          .maybeSingle();
      if (res == null) throw StateError('Car wash was not found.');
      final raw = res['services_json'], pRaw = res['staff_perms'];
      String? signedLogo;
      try {
        signedLogo = await WashgoStorage.signedUrl(db, res['logo_url']);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        isBusy = res['is_busy'] == true;
        autoAccept = res['auto_accept_orders'] == true;
        isOpen = res['is_open'] != false;
        logoUrl = signedLogo;
        loyaltyCtrl.text = (res['loyalty_offer'] ?? '').toString();
        loyaltyWashesCtrl.text = (res['loyalty_target'] ?? 5).toString();
        hoursCtrl.text = (res['working_hours'] ?? '').toString();
        services = raw is List
            ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
            : [];
        if (pRaw is Map) perms = Map<String, dynamic>.from(pRaw);
        loadingSettings = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        settingsError = error.toString();
        loadingSettings = false;
      });
    }
  }

  Future<void> _updateSwitch(String column, bool value) async {
    final previous = column == 'auto_accept_orders' ? autoAccept : isBusy;
    setState(() {
      if (column == 'auto_accept_orders') {
        autoAccept = value;
      } else {
        isBusy = value;
      }
    });
    try {
      await db
          .from('car_washes')
          .update({column: value})
          .eq('id', widget.washId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (column == 'auto_accept_orders') {
          autoAccept = previous;
        } else {
          isBusy = previous;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _pickLogo() async {
    try {
      final img = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 60,
      );
      if (img == null) return;
      final extension = img.name.split('.').last.toLowerCase();
      const contentTypes = {
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'webp': 'image/webp',
      };
      final contentType = contentTypes[extension];
      if (contentType == null ||
          (img.mimeType != null && img.mimeType != contentType)) {
        throw const FormatException('Choose a JPEG, PNG, or WebP image.');
      }
      if (await img.length() > 5 * 1024 * 1024) {
        throw const FormatException('Image must be 5 MB or smaller.');
      }
      final fn =
          'logo_${widget.washId}_${DateTime.now().millisecondsSinceEpoch}.$extension';
      await db.storage
          .from('car_images')
          .uploadBinary(
            fn,
            await img.readAsBytes(),
            fileOptions: FileOptions(contentType: contentType),
          );
      final url = await WashgoStorage.signedUrl(db, fn);
      await db
          .from('car_washes')
          .update({'logo_url': fn})
          .eq('id', widget.washId);
      if (mounted) {
        setState(() => logoUrl = url);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('logo_ok'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _saveSettings() async {
    final loyaltyWashesRequired = int.tryParse(loyaltyWashesCtrl.text.trim());
    if (loyaltyWashesRequired == null ||
        loyaltyWashesRequired < 1 ||
        loyaltyWashesRequired > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.lang == 'tr'
                ? 'Ücretsiz yıkama sayısı 1 ile 100 arasında olmalı.'
                : 'Required washes must be between 1 and 100.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() => saving = true);
    try {
      await db
          .from('car_washes')
          .update({
            'is_open': isOpen,
            'working_hours': hoursCtrl.text.trim(),
            'staff_perms': perms,
            'services_json': services,
            'loyalty_offer': loyaltyCtrl.text.trim(),
            'loyalty_target': loyaltyWashesRequired,
          })
          .eq('id', widget.washId);
      await db.from('services').delete().eq('car_wash_id', widget.washId);
      for (final s in services) {
        if ((s['name'] ?? '').toString().trim().isNotEmpty) {
          await db.from('services').insert({
            'car_wash_id': widget.washId,
            'name': s['name'].toString().trim(),
            'price_sedan':
                double.tryParse((s['price_sedan'] ?? '').toString()) ?? 0,
            'price_suv':
                double.tryParse((s['price_suv'] ?? '').toString()) ?? 0,
          });
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('booked')), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _logout() async {
    try {
      await SessionHelper.signOutAndClearLocalData();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
      return;
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => RoleScreen(lang: widget.lang)),
      (route) => false,
    );
  }

  void _showAppGuide() {
    final guides = {
      'ar': {
        't': '📖 دليل ميزات تطبيق WashGo',
        'b':
            '• 🚗 تسجيل سيارة: سجّل السيارات الحاضرة برقم اللوحة أو الهاتف، وسيتم حفظ بيانات الزبون ومنحه نقطة ولاء تلقائياً.\n\n'
            '• 📋 الطلبات والمواعيد: استقبل حجوزات الزبائن في تبويب المواعيد؛ وعند حضور السيارة اضغط "بدء الغسيل" لتنتقل أوتوماتيكياً للطلبات النشطة.\n\n'
            '• 📸 توثيق الصور: التقط صوراً للسيارة قبل الغسيل وبعده لحفظها في سجل الطلب.\n\n'
            '• 💰 النقود والتقارير: راقب إجمالي الغلة اليومية والأسبوعية والشهرية، وأغلق حساب اليوم بضغطة زر.\n\n'
            '• 📢 العروض والشكاوى: أرسل عروضاً ترويجية فورية لزبائن مغسلتك، وتابع شكاوى الزبائن.\n\n'
            '• 🔐 صلاحيات العمال و QR: حدد رمز دخول خاص للعمال، واطبع كود QR لتعليقه عند الكاشير ليجمع الزبائن نقاط الولاء.',
      },
      'tr': {
        't': '📖 WashGo Uygulama Özellikleri Rehberi',
        'b':
            '• 🚗 Araç Kayıt: Gelen araçları plaka veya telefonla kaydedin; müşteri bilgileri ve sadakat puanı otomatik eklenir.\n\n'
            '• 📋 Randevular ve Aktif Siparişler: Online randevuları onaylayın; araç geldiğinde "Yıkamayı Başlat" butonuna basarak aktif siparişlere aktarın.\n\n'
            '• 📸 Fotoğraf Kaydı: Yıkama öncesi ve sonrası araç fotoğraflarını çekerek sipariş kaydına ekleyin.\n\n'
            '• 💰 Kasa ve Raporlar: Günlük, haftalık ve aylık cironuzu takip edin, gün sonu kasa kapanışı yapın.\n\n'
            '• 📢 Kampanyalar ve Şikayetler: Müşterilerinize anlık kampanya bildirimi gönderin ve geri bildirimleri yönetin.\n\n'
            '• 🔐 Personel Yetkileri ve QR: Personel için ayrı giriş şifresi belirleyin; kasa yanına asmak için QR kodunuzu yazdırın.',
      },
      'en': {
        't': '📖 WashGo App Features Guide',
        'b':
            '• 🚗 Register Car: Register walk-in cars by plate or phone; customer details and loyalty points are saved automatically.\n\n'
            '• 📋 Appointments & Active Orders: Manage scheduled bookings and move them automatically to active orders when starting wash.\n\n'
            '• 📸 Before & After Photos: Capture car photos before and after washing.\n\n'
            '• 💰 Cash & Reports: Track daily, weekly, and monthly revenue.\n\n'
            '• 📢 Offers & Complaints: Send promotional alerts and resolve customer feedback.\n\n'
            '• 🔐 Staff PIN & Shop QR: Set staff permissions and display your shop QR code at the cashier.',
      },
      'fr': {
        't': '📖 Guide des fonctionnalités WashGo',
        'b':
            '• 🚗 Enregistrer un véhicule : Enregistrez les clients par plaque ou téléphone avec cumul automatique des points.\n\n'
            '• 📋 Rendez-vous et Commandes : Gérez les réservations et transférez-les automatiquement au lavage à l\'arrivée.\n\n'
            '• 📸 Photos Avant/Après : Prenez des photos du véhicule.\n\n'
            '• 💰 Caisse et Rapports : Suivez vos recettes quotidiennes et mensuelles.\n\n'
            '• 📢 Offres et Réclamations : Envoyez des promotions et gérez les retours.\n\n'
            '• 🔐 Code Staff & QR Code : Définissez les accès employés et affichez votre QR Code en caisse.',
      },
    };
    final g = guides[widget.lang] ?? guides['en']!;
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(
          g['t']!,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F2C59),
          ),
        ),
        content: SingleChildScrollView(
          child: Text(
            g['b']!,
            style: const TextStyle(height: 1.5, fontSize: 14),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loadingSettings) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (settingsError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Could not load settings: $settingsError'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loadSettings,
                child: Text(tr('retry')),
              ),
            ],
          ),
        ),
      );
    }
    final isAr = widget.lang == 'ar';
    final qrBtnLabel = widget.lang == 'ar'
        ? 'عرض وطباعة QR Code الخاص بمغسلتي'
        : widget.lang == 'tr'
        ? 'Dükkan QR Kodunu Göster'
        : widget.lang == 'fr'
        ? 'Afficher le QR Code de la station'
        : 'Show My Shop QR Code';
    final guideLabel = widget.lang == 'ar'
        ? 'دليل ميزات التطبيق وطريقة الاستخدام'
        : widget.lang == 'tr'
        ? 'Uygulama Özellikleri ve Kullanım Rehberi'
        : widget.lang == 'fr'
        ? 'Guide des fonctionnalités de l\'application'
        : 'App Features & User Guide';
    final logoutLabel = widget.lang == 'ar'
        ? 'تسجيل الخروج'
        : widget.lang == 'tr'
        ? 'Çıkış Yap'
        : widget.lang == 'fr'
        ? 'Déconnexion'
        : 'Logout';
    final appLink = ['https://', 'moussa1150.github.io', '/washgo-ap/'].join();
    final qrImgUrl = Uri.https('api.qrserver.com', '/v1/create-qr-code/', {
      'size': '210x210',
      'data': appLink,
    }).toString();
    return Scaffold(
      appBar: AppBar(title: Text(tr('t_set'))),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.local_offer_outlined),
                  title: Text(tr('t_off')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: Text(tr('t_off'))),
                        body: OwnerOffersTab(
                          lang: widget.lang,
                          washId: widget.washId,
                        ),
                      ),
                    ),
                  ),
                ),
                if (perms['complaints'] == true)
                  ListTile(
                    leading: const Icon(Icons.report_problem_outlined),
                    title: Text(tr('t_cmp')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(tr('t_cmp'))),
                          body: OwnerComplaintsTab(
                            lang: widget.lang,
                            washId: widget.washId,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Center(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundImage: logoUrl != null
                      ? NetworkImage(logoUrl!)
                      : null,
                  child: logoUrl == null
                      ? const Icon(Icons.local_car_wash, size: 36)
                      : null,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.photo_camera),
                  label: Text(tr('change_logo')),
                  onPressed: _pickLogo,
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: Text(
              '${tr('shop_open')}: ${isOpen ? tr('open') : tr('closed')}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isOpen ? Colors.green : Colors.red,
              ),
            ),
            value: isOpen,
            onChanged: (v) => setState(() => isOpen = v),
          ),
          TextField(
            controller: hoursCtrl,
            decoration: InputDecoration(
              labelText: tr('work_hrs'),
              border: const OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            title: Text(tr('auto_ord')),
            value: autoAccept,
            onChanged: (v) => _updateSwitch('auto_accept_orders', v),
          ),
          SwitchListTile(
            title: Text(tr('stop_book')),
            value: isBusy,
            onChanged: (v) => _updateSwitch('is_busy', v),
          ),
          const Divider(),
          OutlinedButton.icon(
            icon: const Icon(Icons.lock_reset),
            label: Text(tr('change_pin')),
            onPressed: _changePins,
          ),
          const SizedBox(height: 8),
          Text(
            isAr
                ? 'صلاحيات العمال عند الدخول برمزهم:'
                : widget.lang == 'tr'
                ? 'Personel Yetkileri:'
                : 'Staff Permissions:',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          CheckboxListTile(
            dense: true,
            title: Text(tr('t_reg')),
            value: perms['reg'] == true,
            onChanged: (v) => setState(() => perms['reg'] = v),
          ),
          CheckboxListTile(
            dense: true,
            title: Text(tr('t_ord')),
            value: perms['ord'] == true,
            onChanged: (v) => setState(() => perms['ord'] = v),
          ),
          CheckboxListTile(
            dense: true,
            title: Text(tr('price')),
            value: perms['prices'] == true,
            onChanged: (v) => setState(() => perms['prices'] = v),
          ),
          CheckboxListTile(
            dense: true,
            title: Text(tr('t_rep')),
            value: perms['rep'] == true,
            onChanged: (v) => setState(() => perms['rep'] = v),
          ),
          CheckboxListTile(
            dense: true,
            title: Text('${tr('t_off')} / ${tr('t_cmp')}'),
            value: perms['offers'] == true,
            onChanged: (v) => setState(() {
              perms['offers'] = v;
              perms['complaints'] = v;
            }),
          ),
          const Divider(),
          ...services.asMap().entries.map((entry) {
            final i = entry.key;
            final item = entry.value;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: item['name'] ?? '',
                            decoration: InputDecoration(
                              labelText: tr('srv_name'),
                            ),
                            onChanged: (v) => services[i]['name'] = v,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => setState(() => services.removeAt(i)),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: (item['price_sedan'] ?? '')
                                .toString(),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr('p_sedan'),
                            ),
                            onChanged: (v) => services[i]['price_sedan'] = v,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            initialValue: (item['price_suv'] ?? '').toString(),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(labelText: tr('p_suv')),
                            onChanged: (v) => services[i]['price_suv'] = v,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          TextButton.icon(
            icon: const Icon(Icons.add_circle),
            label: Text(tr('add_srv')),
            onPressed: () => setState(
              () => services.add({
                'name': '',
                'price_sedan': '',
                'price_suv': '',
              }),
            ),
          ),
          TextField(
            controller: loyaltyCtrl,
            decoration: InputDecoration(
              labelText: tr('loyalty_lbl'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: loyaltyWashesCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: tr('loyalty_washes_required'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.qr_code_2, size: 26),
            label: Text(qrBtnLabel),
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => AlertDialog(
                  title: Text(qrBtnLabel, textAlign: TextAlign.center),
                  content: SizedBox(
                    width: 240,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.network(qrImgUrl, width: 210, height: 210),
                        const SizedBox(height: 10),
                        Text(
                          loyaltyCtrl.text.trim(),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.help_outline, size: 24),
            label: Text(guideLabel),
            onPressed: _showAppGuide,
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: saving ? null : _saveSettings,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(14),
              backgroundColor: const Color(0xFF00A8E8),
              foregroundColor: Colors.white,
            ),
            child: Text(tr('save')),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout, color: Colors.red),
            label: Text(
              logoutLabel,
              style: const TextStyle(
                color: Colors.red,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.all(14),
              side: const BorderSide(color: Colors.red, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _logout,
          ),
        ],
      ),
    );
  }
}
