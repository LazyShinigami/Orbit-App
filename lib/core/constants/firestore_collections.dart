/// Canonical Firestore collection names used across the app.
///
/// Data repositories, backup services and one-off screens all read from these
/// same collections. Keeping the names here stops the live data paths and the
/// backup paths from drifting apart.
abstract final class FirestoreCollections {
  static const vault = 'vault';
  static const notes = 'notes';
  static const noteBlocks = 'blocks';
  static const planner = 'planner';
  static const periodCycles = 'periodCycles';
  static const periodLogs = 'periodLogs';
  static const periodSettings = 'periodSettings';
  static const pulseHabits = 'pulseHabits';
  static const pulseGoals = 'pulseGoals';
  static const pulseLogs = 'pulseLogs';
  static const pulseSettings = 'pulseSettings';
  static const pedometer = 'pedometer';
  static const geoMemories = 'geoMemories';
  static const geoCollections = 'geoCollections';
  static const backupLogs = 'backupLogs';
  static const backupFiles = 'files';

  /// Legacy per-user paths. Read only; new writes use the top-level
  /// collections above.
  static const users = 'users';
  static const legacyPasswords = 'passwords';
}
