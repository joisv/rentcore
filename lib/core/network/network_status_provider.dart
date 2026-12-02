import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/api_constants.dart';
import 'api_client.dart';

enum NetworkStatus {
  online,
  offline,
  checking,
}

class NetworkStatusNotifier extends Notifier<NetworkStatus> {
  @override
  NetworkStatus build() {
    // Hook up ApiClient connectivity callback
    void callback(bool isConnected) {
      if (!ref.mounted) return;
      if (isConnected && state != NetworkStatus.online) {
        state = NetworkStatus.online;
      } else if (!isConnected && state != NetworkStatus.offline) {
        state = NetworkStatus.offline;
      }
    }

    ApiClient().onConnectivityChanged = callback;
    ref.onDispose(() {
      if (identical(ApiClient().onConnectivityChanged, callback)) {
        ApiClient().onConnectivityChanged = null;
      }
    });
    return NetworkStatus.online;
  }

  void setOffline() {
    state = NetworkStatus.offline;
  }

  void setOnline() {
    state = NetworkStatus.online;
  }

  Future<bool> checkConnectivity() async {
    state = NetworkStatus.checking;
    try {
      const probeTimeout = Duration(seconds: 4);
      final response = await ApiClient().dio
          .get(
            ApiConstants.appConfig,
            options: Options(
              sendTimeout: probeTimeout,
              receiveTimeout: probeTimeout,
              extra: const {'_no_retry': true},
              validateStatus: (s) => s != null && s < 500,
            ),
          )
          .timeout(probeTimeout);
      if (!ref.mounted) return false;
      if (response.statusCode != null && response.statusCode! < 500) {
        state = NetworkStatus.online;
        return true;
      }
    } catch (_) {
      // Any network error confirms offline state
    }
    if (!ref.mounted) return false;
    state = NetworkStatus.offline;
    return false;
  }
}

final networkStatusProvider =
    NotifierProvider<NetworkStatusNotifier, NetworkStatus>(NetworkStatusNotifier.new);
