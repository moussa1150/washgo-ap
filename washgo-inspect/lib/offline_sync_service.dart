import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OfflineSyncService {
  static const _pendingBoxName = 'washgo_pending_sync';
  static const _cacheBoxName = 'washgo_offline_cache';

  static late Box<Map> _pendingBox;
  static late Box<dynamic> _cacheBox;
  static StreamSubscription<List<ConnectivityResult>>?
  _connectivitySubscription;
  static bool _syncing = false;
  static bool _initialized = false;

  static final ValueNotifier<int> pendingCount = ValueNotifier(0);
  static final ValueNotifier<String?> syncError = ValueNotifier(null);

  static Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Hive.initFlutter();
      _pendingBox = await Hive.openBox<Map>(_pendingBoxName);
      _cacheBox = await Hive.openBox<dynamic>(_cacheBoxName);
      _initialized = true;
      await _refreshPendingCount();

      _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
        (results) {
          if (results.any((result) => result != ConnectivityResult.none)) {
            unawaited(syncPending());
          }
        },
        onError: (Object error) {
          syncError.value = error.toString();
        },
      );
      await syncPending();
    } catch (error) {
      _initialized = false;
      syncError.value = error.toString();
    }
  }

  static Future<void> dispose() async {
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
  }

  static Future<void> cacheList(String key, List<Map<String, dynamic>> value) {
    if (!_initialized) return Future.value();
    return _cacheBox.put(key, value);
  }

  static List<Map<String, dynamic>>? readCachedList(String key) {
    if (!_initialized) return null;
    final value = _cacheBox.get(key);
    if (value is! List) return null;
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<OfflineOrderResult> saveOrder({
    required Map<String, dynamic>? customer,
    required Map<String, dynamic> vehicle,
    required Map<String, dynamic> order,
  }) async {
    if (!_initialized) {
      throw StateError('Offline order storage is unavailable.');
    }
    final id = _newUuid();
    await _pendingBox.put(id, {
      'id': id,
      'customer': customer,
      'vehicle': vehicle,
      'order': order,
      'queued_at': DateTime.now().toUtc().toIso8601String(),
    });
    await _refreshPendingCount();

    if (!await _hasConnection()) {
      return const OfflineOrderResult(synced: false);
    }

    try {
      final customerId = await _syncOrder(id);
      await _pendingBox.delete(id);
      syncError.value = null;
      await _refreshPendingCount();
      return OfflineOrderResult(synced: true, customerId: customerId);
    } catch (error) {
      if (_isNetworkError(error) || !await _hasConnection()) {
        syncError.value = null;
        return const OfflineOrderResult(synced: false);
      }
      syncError.value = error.toString();
      await _refreshPendingCount();
      rethrow;
    }
  }

  static Future<void> syncPending() async {
    if (!_initialized || _syncing || !await _hasConnection()) return;
    _syncing = true;
    Object? syncFailure;
    try {
      for (final id in _pendingBox.keys.toList()) {
        try {
          await _syncOrder(id.toString());
          await _pendingBox.delete(id);
        } catch (error) {
          syncFailure ??= error;
          if (_isNetworkError(error) || !await _hasConnection()) break;
        }
      }
    } finally {
      _syncing = false;
      await _refreshPendingCount();
      if (_pendingBox.isEmpty) {
        syncError.value = null;
      } else if (syncFailure != null) {
        syncError.value = syncFailure.toString();
      }
    }
  }

  static Future<bool> _hasConnection() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isOffline() async => !await _hasConnection();

  static bool isNetworkFailure(Object error) => _isNetworkError(error);

  static Future<String?> _syncOrder(String id) async {
    final stored = _pendingBox.get(id);
    if (stored == null) return null;
    final record = Map<String, dynamic>.from(stored);
    final client = Supabase.instance.client;

    String? customerId;
    final rawCustomer = record['customer'];
    if (rawCustomer is Map) {
      final customer = Map<String, dynamic>.from(rawCustomer);
      final phone = (customer['phone'] ?? '').toString().trim();
      final existingId = customer['id']?.toString();
      final profile = {
        if (customer.containsKey('full_name'))
          'full_name': customer['full_name'],
        if (customer.containsKey('preferred_language'))
          'preferred_language': customer['preferred_language'],
        if (customer['has_app'] == true) 'has_app': true,
      };
      if (existingId != null) {
        if (phone.isNotEmpty) profile['phone'] = phone;
        await client.from('users').update(profile).eq('id', existingId);
        customerId = existingId;
      } else if (phone.isNotEmpty) {
        final existing = await client
            .from('users')
            .select('id')
            .eq('phone', phone)
            .maybeSingle();
        if (existing != null) {
          final existingCustomerId = existing['id'].toString();
          customerId = existingCustomerId;
          if (phone.isNotEmpty) profile['phone'] = phone;
          await client
              .from('users')
              .update(profile)
              .eq('id', existingCustomerId);
        } else {
          final savedCustomer = await client
              .from('users')
              .insert(customer)
              .select('id')
              .single();
          customerId = savedCustomer['id'].toString();
        }
      }
    }

    final vehicle = Map<String, dynamic>.from(record['vehicle'] as Map);
    if (customerId != null) vehicle['owner_id'] = customerId;
    final savedVehicle = await client
        .from('vehicles')
        .upsert(vehicle, onConflict: 'plate_number')
        .select('id')
        .single();

    final order = Map<String, dynamic>.from(record['order'] as Map)
      ..['id'] = id
      ..['vehicle_id'] = savedVehicle['id'];
    if (customerId != null) order['customer_id'] = customerId;

    try {
      await client.from('orders').insert(order);
    } catch (_) {
      final existing = await client
          .from('orders')
          .select('id')
          .eq('id', id)
          .maybeSingle();
      if (existing == null) rethrow;
    }
    return customerId;
  }

  static Future<void> _refreshPendingCount() async {
    if (!_initialized) return;
    pendingCount.value = _pendingBox.length;
  }

  static bool _isNetworkError(Object error) =>
      error is TimeoutException ||
      error is ClientException ||
      error.runtimeType.toString().contains('RetryableFetchException') ||
      error.toString().contains('SocketException') ||
      error.toString().contains('Failed host lookup') ||
      error.toString().contains('XMLHttpRequest error') ||
      error.toString().contains('NetworkError');

  static String _newUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

class OfflineOrderResult {
  final bool synced;
  final String? customerId;

  const OfflineOrderResult({required this.synced, this.customerId});
}

class OfflineSyncBanner extends StatelessWidget {
  final String lang;

  const OfflineSyncBanner({super.key, required this.lang});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: OfflineSyncService.pendingCount,
      builder: (context, count, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: OfflineSyncService.syncError,
          builder: (context, error, _) {
            if (count == 0 && error == null) return const SizedBox.shrink();
            String localized(String ar, String tr, String fr, String en) {
              if (lang == 'ar') return ar;
              if (lang == 'tr') return tr;
              if (lang == 'fr') return fr;
              return en;
            }

            final message = error != null
                ? localized(
                    'تعذرت مزامنة الطلبات: $error',
                    'Senkronizasyon başarısız: $error',
                    'Échec de la synchronisation : $error',
                    'Sync failed: $error',
                  )
                : localized(
                    'طلبات بانتظار المزامنة: $count',
                    'Senkronizasyon bekleyen siparişler: $count',
                    'Commandes en attente de synchronisation : $count',
                    'Orders waiting to sync: $count',
                  );
            return Material(
              color: error == null
                  ? const Color(0xFFFFF3CD)
                  : const Color(0xFFFFE2E2),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  top: 4,
                  bottom: 4,
                  end: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: localized(
                        'مزامنة الآن',
                        'Şimdi eşitle',
                        'Synchroniser',
                        'Sync now',
                      ),
                      onPressed: OfflineSyncService.syncPending,
                      icon: const Icon(Icons.sync),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
