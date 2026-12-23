/// Local notification preferences for SplitMate.
///
/// These control in-app preference switches only (no push notifications or FCM
/// delivery are configured in this phase).
class NotificationPreferences {
  const NotificationPreferences({
    this.expenseActivity = true,
    this.settlementActivity = true,
    this.groupActivity = true,
  });

  final bool expenseActivity;
  final bool settlementActivity;
  final bool groupActivity;

  NotificationPreferences copyWith({
    bool? expenseActivity,
    bool? settlementActivity,
    bool? groupActivity,
  }) {
    return NotificationPreferences(
      expenseActivity: expenseActivity ?? this.expenseActivity,
      settlementActivity: settlementActivity ?? this.settlementActivity,
      groupActivity: groupActivity ?? this.groupActivity,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NotificationPreferences &&
        other.expenseActivity == expenseActivity &&
        other.settlementActivity == settlementActivity &&
        other.groupActivity == groupActivity;
  }

  @override
  int get hashCode =>
      Object.hash(expenseActivity, settlementActivity, groupActivity);
}
