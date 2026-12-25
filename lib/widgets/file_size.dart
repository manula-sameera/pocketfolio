import '../l10n/app_localizations.dart';

/// Megabytes with one decimal, as phones show them.
String fileSize(AppLocalizations l10n, int bytes) => l10n.megabytes(bytes / 1000000);
