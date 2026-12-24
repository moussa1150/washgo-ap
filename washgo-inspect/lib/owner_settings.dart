import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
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
      loyaltyWashesCtrl = TextEditingController(text: '5'),
      shopNameCtrl = TextEditingController(),
      contactPhoneCtrl = TextEditingController(),
      addressCtrl = TextEditingController();
  double? shopLat, shopLng;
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
    shopNameCtrl.dispose();
    contactPhoneCtrl.dispose();
    addressCtrl.dispose();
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
            'name, address, contact_phone, lat, lng, services_json, staff_perms, is_busy, auto_accept_orders, is_open, logo_url, loyalty_offer, loyalty_target, working_hours',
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
        shopNameCtrl.text = (res['name'] ?? '').toString();
        contactPhoneCtrl.text = (res['contact_phone'] ?? '').toString();
        addressCtrl.text = (res['address'] ?? '').toString();
        shopLat = (res['lat'] as num?)?.toDouble();
        shopLng = (res['lng'] as num?)?.toDouble();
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

  Future<void> _getShopLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Konum servisleri kapalı.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('Konum izni verilmedi.');
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        shopLat = position.latitude;
        shopLng = position.longitude;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: Colors.red),
      );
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
            'name': shopNameCtrl.text.trim(),
            'contact_phone': contactPhoneCtrl.text.trim(),
            'address': addressCtrl.text.trim(),
            'lat': shopLat,
            'lng': shopLng,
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
    String localize(String ar, String tr) => widget.lang == 'ar' ? ar : tr;
    final title = localize(
      'دليل الاستخدام التفصيلي — من أصغر ميزة إلى أكبر وحدة',
      'Detaylı Kullanım Rehberi — Küçükten Büyüğe Tüm Özellikler',
    );
    final topics = [
      (
        Icons.directions_car,
        localize(
          'تسجيل السيارة والاقتراحات',
          'Araç kaydı ve marka/model önerileri',
        ),
        localize(
          'أدخل اللوحة أو الهاتف لاسترجاع بيانات العميل والسيارة. اختر الماركة والموديل من الاقتراحات أو اكتبها يدوياً، ثم أضف الملاحظات ونوع السيارة والخدمة.',
          'Plaka veya telefonla kayıtlı araç ve müşteri bilgilerini bulun. Marka ve model önerilerinden seçim yapın ya da elle yazın; not, araç tipi ve hizmeti belirleyin.',
        ),
      ),
      (
        Icons.view_kanban,
        localize('لوحة الغسيل والمؤقتات', 'Yıkama panosu ve sayaçlar'),
        localize(
          'تُظهر لوحة الطلبات الانتظار والغسيل والجاهز معاً. ابدأ الغسيل لتشغيل المؤقت، ثم انقل السيارة إلى جاهز؛ يتوقف تأثير الحركة عند الجاهزية.',
          'Sipariş panosu Bekliyor ve Yıkanıyor/Hazır sütunlarını birlikte gösterir. Yıkamayı başlatınca süre görünür; Hazır yapıldığında hareketli vurgu durur.',
        ),
      ),
      (
        Icons.calendar_month,
        localize('المواعيد ورابط المتابعة', 'Randevular ve takip bağlantısı'),
        localize(
          'راجع المواعيد ووافق عليها أو ارفضها. أرسل رابط واتساب لمتابعة الحالة، واستخدم صور قبل الغسيل وبعده. تنبهك إشعارات التطبيق عند وصول المواعيد وتغيّر الحالة.',
          'Randevuları onaylayın veya reddedin. Durum takibi için WhatsApp bağlantısı gönderin, yıkama öncesi/sonrası fotoğraf ekleyin. Yeni randevu ve durumlarda bildirim alın.',
        ),
      ),
      (
        Icons.stars,
        localize('نظام الولاء والمكافآت', 'Sadakat sistemi ve ödüller'),
        localize(
          'تُسجّل الزيارات المؤهلة وتُعرض نقاط الولاء والتقدم نحو الغسلة المجانية للعميل. راجع العرض والعدد المطلوب من الإعدادات.',
          'Uygun yıkamalar sadakat ilerlemesine eklenir ve müşteriye gösterilir. Ücretsiz yıkama hedefini ve kampanya metnini Ayarlar bölümünden yönetin.',
        ),
      ),
      (
        Icons.account_balance_wallet,
        localize(
          'النقد والمصروفات والديون والتاريخ',
          'Kasa, gider, borç ve müşteri geçmişi',
        ),
        localize(
          'تابع إيرادات النقد والبطاقة، أضف المصروفات، وحصّل الديون لتحديث الكاش. تقارير الطلبات تعرض اللوحة والعميل والخدمة والسعر وطريقة الدفع وأوقات المراحل.',
          'Nakit/kart gelirini izleyin, gider ekleyin ve tahsilat yaparak kasayı güncelleyin. Raporlarda plaka, müşteri, hizmet, tutar, ödeme ve aşama saatlerini görüntüleyin.',
        ),
      ),
      (
        Icons.campaign,
        localize('العروض للعملاء', 'Müşterilere kampanya gönderimi'),
        localize(
          'أنشئ عرضاً بعنوان ونص واضحين ثم أرسله لعملاء المغسلة. راجع اللوحة والهاتف لتحديد العملاء وإرسال رسالة واتساب مباشرة.',
          'Başlık ve açıklamayla kampanya oluşturun. Müşterileri plaka, ad ve telefonla bulun; WhatsApp ile doğrudan paylaşın.',
        ),
      ),
      (
        Icons.store,
        localize(
          'ملف المتجر وQR والموظفون والعمل دون اتصال',
          'Dükkan profili, QR, personel ve çevrimdışı çalışma',
        ),
        localize(
          'حدّث الاسم والهاتف والعنوان وموقع GPS. اعرض QR للمتجر، غيّر PIN الموظفين وصلاحياتهم، واستفد من المزامنة عند عودة الاتصال.',
          'Dükkan adı, telefonu, adresi ve GPS konumunu güncelleyin. QR kodunu gösterin, personel PIN/yetkilerini düzenleyin; bağlantı gelince çevrimdışı kayıtlar eşitlenir.',
        ),
      ),
    ];
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final (icon, heading, body) in topics)
                  Card(
                    color: const Color(0xFFF5F7FF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFDCE3FF)),
                    ),
                    child: ExpansionTile(
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFFE2E8FF),
                        child: Icon(icon, color: const Color(0xFF293B8F)),
                      ),
                      title: Text(
                        heading,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      children: [
                        Text(body, style: const TextStyle(height: 1.5)),
                      ],
                    ),
                  ),
              ],
            ),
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
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F3FF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFCBD3FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Color(0xFFDCE3FF),
                      child: Icon(Icons.storefront, color: Color(0xFF293B8F)),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Dükkan Bilgilerini Düzenle',
                        style: TextStyle(
                          color: Color(0xFF18295F),
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: shopNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dükkan Adı',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contactPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'İletişim Telefonu',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Adres ve Konum',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _getShopLocation,
                  icon: const Icon(Icons.my_location),
                  label: Text(
                    shopLat != null && shopLng != null
                        ? 'Mevcut Konumu Güncelle (GPS)'
                        : 'Mevcut Konumu Al (GPS)',
                  ),
                ),
                if (shopLat != null && shopLng != null)
                  Text(
                    'GPS: ${shopLat!.toStringAsFixed(5)}, ${shopLng!.toStringAsFixed(5)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF293B8F),
                      fontSize: 12,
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
