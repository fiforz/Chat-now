enum AppFlavor {
  dev,
  prod,
}

class AppEnvironment {
  static const flavorName =
      String.fromEnvironment('APP_FLAVOR', defaultValue: 'prod');

  static AppFlavor get flavor {
    return flavorName == 'dev' ? AppFlavor.dev : AppFlavor.prod;
  }

  static const prodApiBaseUrl = 'https://fiforz.duckdns.org/fif-im';
  static const prodWsBaseUrl = 'wss://fiforz.duckdns.org/fif-im/ws';
  static const devApiBaseUrl = prodApiBaseUrl;
  static const devWsBaseUrl = prodWsBaseUrl;

  static String get apiBaseUrl {
    return flavor == AppFlavor.dev ? devApiBaseUrl : prodApiBaseUrl;
  }

  static String get wsBaseUrl {
    return flavor == AppFlavor.dev ? devWsBaseUrl : prodWsBaseUrl;
  }
}
