enum AppLanguage {
  english('en', 'English', '🇬🇧'),
  german('de', 'Deutsch', '🇩🇪'),
  spanish('es', 'Español', '🇪🇸'),
  italian('it', 'Italiano', '🇮🇹'),
  french('fr', 'Français', '🇫🇷');

  const AppLanguage(this.code, this.displayName, this.flagEmoji);

  final String code;
  final String displayName;
  final String flagEmoji;

  static AppLanguage fromCode(String? code) => values.firstWhere(
    (language) => language.code == code,
    orElse: () => AppLanguage.english,
  );
}

enum MeasurementSystem { metric, imperial }

class AppSettings {
  const AppSettings({
    this.language = AppLanguage.english,
    this.measurementSystem = MeasurementSystem.metric,
    this.dailySpeedKmh = defaultDailySpeedKmh,
  });

  static const defaultDailySpeedKmh = 4.0;
  static const minimumDailySpeedKmh = 1.0;
  static const maximumDailySpeedKmh = 8.0;

  final double dailySpeedKmh;
  final AppLanguage language;
  final MeasurementSystem measurementSystem;

  AppSettings copyWith({
    AppLanguage? language,
    MeasurementSystem? measurementSystem,
    double? dailySpeedKmh,
  }) => AppSettings(
    language: language ?? this.language,
    dailySpeedKmh: dailySpeedKmh ?? this.dailySpeedKmh,
    measurementSystem: measurementSystem ?? this.measurementSystem,
  );
}
