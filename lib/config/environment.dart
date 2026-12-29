// Environment configuration for the app.
//
// Build with different environments using:
// - Development: flutter run
// - Testing: flutter run --dart-define=ENVIRONMENT=testing
// - Staging: flutter run --dart-define=ENVIRONMENT=staging
// - Production: flutter run --dart-define=ENVIRONMENT=production

enum Environment { development, testing, staging, production }

class EnvironmentConfig {
  static const String _environment = String.fromEnvironment(
    'ENVIRONMENT',
    defaultValue: 'development',
  );

  static Environment get current {
    switch (_environment) {
      case 'production':
        return Environment.production;
      case 'staging':
        return Environment.staging;
      case 'testing':
        return Environment.testing;
      default:
        return Environment.development;
    }
  }

  static bool get isTesting => current == Environment.testing;
  static bool get isStaging => current == Environment.staging;
  static bool get isProduction => current == Environment.production;

  static String get name {
    switch (current) {
      case Environment.production:
        return 'Production';
      case Environment.staging:
        return 'Staging';
      case Environment.testing:
        return 'Testing';
      case Environment.development:
        return 'Development';
    }
  }

  // Note: the app deliberately ships no analytics or crash reporting
  // SDKs; adding one is a privacy decision, not a config flip.

  /// Log level based on environment
  static LogLevel get logLevel {
    switch (current) {
      case Environment.production:
        return LogLevel.error;
      case Environment.staging:
        return LogLevel.warning;
      case Environment.testing:
        return LogLevel.warning;
      case Environment.development:
        return LogLevel.debug;
    }
  }
}

enum LogLevel { debug, info, warning, error }
