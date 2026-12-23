import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import '../models/app_notification.dart';
import '../models/group_activity.dart';
import 'firestore_service.dart';

/// Exception thrown by [NotificationService] containing a readable message.
class NotificationServiceException implements Exception {
  const NotificationServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service managing per-user in-app notifications stored at
/// `users/{uid}/notifications/{notificationId}`.
///
/// NOTE: While Firestore security rules remain open (`allow read, write: if true;`)
/// for course requirements, database-level enforcement is unavailable. All
/// service methods still scope reads and updates to the authenticated user's UID.
class NotificationService {
  NotificationService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    FirestoreService? firestoreService,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _firestoreService =
            firestoreService ?? FirestoreService(firestore: firestore);

  /// Subcollection name under each user document (`users/{uid}/notifications`).
  static const String notificationsSubcollection = 'notifications';

  /// Default number of notifications fetched or streamed.
  static const int defaultLimit = 50;

  /// Safe ceiling below Firestore's 500-write batch/transaction limit.
  static const int maxAtomicRecipients = 450;

  static const String _usersCollection = 'users';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final FirestoreService _firestoreService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> _notificationsCollection(
    String uid,
  ) {
    return _db
        .collection(_usersCollection)
        .doc(uid.trim())
        .collection(notificationsSubcollection);
  }

  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const NotificationServiceException(
        'Please sign in to view notifications.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  /// Trims, deduplicates, and removes [actorUid] and empty entries so the
  /// acting user is never notified about their own action and no recipient
  /// receives duplicate notifications for the same event.
  static List<String> resolveRecipients({
    required Iterable<String> candidateUids,
    required String actorUid,
  }) {
    final normalizedActor = actorUid.trim();
    final seen = <String>{};
    final result = <String>[];
    for (final raw in candidateUids) {
      final uid = raw.trim();
      if (uid.isEmpty || uid == normalizedActor) continue;
      if (seen.add(uid)) {
        result.add(uid);
      }
    }
    return result;
  }

  /// Returns a Firestore document reference for a notification under
  /// `users/{recipientUid}/notifications`.
  ///
  /// When [activityId] is provided, uses a deterministic ID
  /// (`{activityId}_{recipientUid}`) so retries can never create duplicates.
  DocumentReference<Map<String, dynamic>> notificationDoc({
    required String recipientUid,
    String? activityId,
  }) {
    final col = _notificationsCollection(recipientUid);
    final trimmedActivity = (activityId ?? '').trim();
    if (trimmedActivity.isNotEmpty) {
      return col.doc('${trimmedActivity}_${recipientUid.trim()}');
    }
    return col.doc();
  }

  /// Resolves the best display name for the acting user without inventing one.
  Future<String> resolveActorDisplayName({
    required String actorUid,
    String? fallbackName,
  }) async {
    final trimmedUid = actorUid.trim();
    if (trimmedUid.isNotEmpty) {
      try {
        final profile = await _firestoreService.getUserProfile(trimmedUid);
        final profileName = profile?.displayName.trim() ?? '';
        if (profileName.isNotEmpty) return profileName;
        final profileEmail = profile?.email.trim() ?? '';
        if (profileEmail.isNotEmpty) return profileEmail;
      } catch (_) {
        // Fall back to Firebase Auth metadata below.
      }
    }

    final currentUser = _auth.currentUser;
    if (currentUser != null && currentUser.uid.trim() == trimmedUid) {
      final authName = currentUser.displayName?.trim() ?? '';
      if (authName.isNotEmpty) return authName;
      final authEmail = currentUser.email?.trim() ?? '';
      if (authEmail.isNotEmpty) return authEmail;
    }

    final fallback = (fallbackName ?? '').trim();
    return fallback.isNotEmpty ? fallback : 'Member';
  }

  AppNotification _buildNotification({
    required String notificationId,
    required String recipientUid,
    required String groupId,
    required String groupName,
    required String actorUid,
    required String actorDisplayName,
    String? activityId,
    required NotificationType notificationType,
    required String title,
    required String message,
    required ActivityTargetType targetType,
    required String targetId,
  }) {
    return AppNotification(
      notificationId: notificationId,
      recipientUid: recipientUid,
      groupId: groupId.trim(),
      groupName: groupName.trim(),
      actorUid: actorUid.trim(),
      actorDisplayName: actorDisplayName.trim().isNotEmpty
          ? actorDisplayName.trim()
          : 'Member',
      activityId: (activityId ?? '').trim().isNotEmpty
          ? activityId!.trim()
          : null,
      notificationType: notificationType,
      title: title.trim().isNotEmpty
          ? title.trim()
          : notificationType.defaultTitle,
      message: message.trim(),
      isRead: false,
      targetType: targetType,
      targetId: targetId.trim(),
    );
  }

  /// Stages deduplicated, non-actor notifications onto an existing [WriteBatch].
  void stageNotificationsInBatch({
    required WriteBatch batch,
    required Iterable<String> recipientUids,
    required String actorUid,
    required String actorDisplayName,
    required String groupId,
    required String groupName,
    String? activityId,
    required NotificationType notificationType,
    required String title,
    required String message,
    required ActivityTargetType targetType,
    required String targetId,
    String Function(String recipientUid)? messageForRecipient,
  }) {
    final recipients = resolveRecipients(
      candidateUids: recipientUids,
      actorUid: actorUid,
    );
    for (final recipientUid in recipients) {
      final docRef = notificationDoc(
        recipientUid: recipientUid,
        activityId: activityId,
      );
      final notification = _buildNotification(
        notificationId: docRef.id,
        recipientUid: recipientUid,
        groupId: groupId,
        groupName: groupName,
        actorUid: actorUid,
        actorDisplayName: actorDisplayName,
        activityId: activityId,
        notificationType: notificationType,
        title: title,
        message: messageForRecipient != null
            ? messageForRecipient(recipientUid)
            : message,
        targetType: targetType,
        targetId: targetId,
      );
      batch.set(docRef, notification.toCreateMap());
    }
  }

  /// Stages deduplicated, non-actor notifications onto an existing
  /// [Transaction] so aborted transactions never write notifications.
  void stageNotificationsInTransaction({
    required Transaction transaction,
    required Iterable<String> recipientUids,
    required String actorUid,
    required String actorDisplayName,
    required String groupId,
    required String groupName,
    String? activityId,
    required NotificationType notificationType,
    required String title,
    required String message,
    required ActivityTargetType targetType,
    required String targetId,
    String Function(String recipientUid)? messageForRecipient,
  }) {
    final recipients = resolveRecipients(
      candidateUids: recipientUids,
      actorUid: actorUid,
    );
    for (final recipientUid in recipients) {
      final docRef = notificationDoc(
        recipientUid: recipientUid,
        activityId: activityId,
      );
      final notification = _buildNotification(
        notificationId: docRef.id,
        recipientUid: recipientUid,
        groupId: groupId,
        groupName: groupName,
        actorUid: actorUid,
        actorDisplayName: actorDisplayName,
        activityId: activityId,
        notificationType: notificationType,
        title: title,
        message: messageForRecipient != null
            ? messageForRecipient(recipientUid)
            : message,
        targetType: targetType,
        targetId: targetId,
      );
      transaction.set(docRef, notification.toCreateMap());
    }
  }

  /// Creates notifications in chunked [WriteBatch] commits for large groups
  /// exceeding [maxAtomicRecipients].
  Future<void> createNotificationsChunked({
    required Iterable<String> recipientUids,
    required String actorUid,
    required String actorDisplayName,
    required String groupId,
    required String groupName,
    String? activityId,
    required NotificationType notificationType,
    required String title,
    required String message,
    required ActivityTargetType targetType,
    required String targetId,
    String Function(String recipientUid)? messageForRecipient,
  }) async {
    final recipients = resolveRecipients(
      candidateUids: recipientUids,
      actorUid: actorUid,
    );
    for (var i = 0; i < recipients.length; i += maxAtomicRecipients) {
      final end = (i + maxAtomicRecipients < recipients.length)
          ? i + maxAtomicRecipients
          : recipients.length;
      final chunk = recipients.sublist(i, end);
      final batch = _db.batch();
      stageNotificationsInBatch(
        batch: batch,
        recipientUids: chunk,
        actorUid: actorUid,
        actorDisplayName: actorDisplayName,
        groupId: groupId,
        groupName: groupName,
        activityId: activityId,
        notificationType: notificationType,
        title: title,
        message: message,
        targetType: targetType,
        targetId: targetId,
        messageForRecipient: messageForRecipient,
      );
      await batch.commit();
    }
  }

  /// Streams the authenticated user's notifications ordered newest first.
  Stream<List<AppNotification>> watchCurrentUserNotifications({
    int limit = defaultLimit,
  }) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on NotificationServiceException catch (e) {
      return Stream.error(e);
    } catch (_) {
      return Stream.error(
        const NotificationServiceException(
          'Could not access notifications. Please try again.',
        ),
      );
    }

    final effectiveLimit = limit > 0 ? limit : defaultLimit;

    return _notificationsCollection(uid)
        .orderBy('createdAt', descending: true)
        .limit(effectiveLimit)
        .snapshots()
        .map(
          (snapshot) => _sortNotifications(
            snapshot.docs
                .map(
                  (doc) => AppNotification.fromDocument(
                    doc,
                    recipientUid: uid,
                  ),
                )
                .toList(growable: false),
          ),
        )
        .handleError((Object error) {
      if (error is FirebaseException) {
        throw NotificationServiceException(
          mapNotificationError(error),
          code: error.code,
        );
      }
      if (error is NotificationServiceException) {
        throw error;
      }
      throw const NotificationServiceException(
        'Could not listen for notifications. Please try again.',
      );
    });
  }

  /// Streams the count of unread notifications for the signed-in user.
  ///
  /// Returns `0` safely when signed out or if Firebase is unavailable.
  Stream<int> watchUnreadCount({int limit = 100}) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } catch (_) {
      return Stream.value(0);
    }

    final effectiveLimit = limit > 0 ? limit : 100;

    return _notificationsCollection(uid)
        .where('isRead', isEqualTo: false)
        .limit(effectiveLimit)
        .snapshots()
        .map((snapshot) => snapshot.docs.length)
        .handleError((Object _) {
      // Badge count stays non-fatal if transient stream errors occur.
    });
  }

  /// Fetches the authenticated user's notification history, newest first.
  Future<List<AppNotification>> getCurrentUserNotifications({
    int limit = defaultLimit,
  }) async {
    final uid = _requireCurrentUid();
    final effectiveLimit = limit > 0 ? limit : defaultLimit;

    try {
      final snapshot = await _notificationsCollection(uid)
          .orderBy('createdAt', descending: true)
          .limit(effectiveLimit)
          .get();
      return _sortNotifications(
        snapshot.docs
            .map(
              (doc) => AppNotification.fromDocument(
                doc,
                recipientUid: uid,
              ),
            )
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw NotificationServiceException(
        mapNotificationError(e),
        code: e.code,
      );
    } on NotificationServiceException {
      rethrow;
    } catch (_) {
      throw const NotificationServiceException(
        'Could not load notifications. Please try again.',
      );
    }
  }

  /// Marks a single notification as read strictly under the current user's UID.
  Future<void> markAsRead(String notificationId) async {
    final uid = _requireCurrentUid();
    final trimmedId = notificationId.trim();
    if (trimmedId.isEmpty) {
      throw const NotificationServiceException(
        'Invalid notification ID.',
        code: 'invalid-argument',
      );
    }

    try {
      await _notificationsCollection(uid).doc(trimmedId).update(
        <String, dynamic>{'isRead': true},
      );
    } on FirebaseException catch (e) {
      throw NotificationServiceException(
        mapNotificationError(e),
        code: e.code,
      );
    } on NotificationServiceException {
      rethrow;
    } catch (_) {
      throw const NotificationServiceException(
        'Could not update notification status. Please try again.',
      );
    }
  }

  /// Marks all unread notifications as read for the current user in chunks
  /// safely below Firestore's 500-write batch limit.
  Future<void> markAllAsRead() async {
    final uid = _requireCurrentUid();

    try {
      final snapshot = await _notificationsCollection(uid)
          .where('isRead', isEqualTo: false)
          .get();
      if (snapshot.docs.isEmpty) return;

      final docs = snapshot.docs;
      for (var i = 0; i < docs.length; i += maxAtomicRecipients) {
        final end = (i + maxAtomicRecipients < docs.length)
            ? i + maxAtomicRecipients
            : docs.length;
        final batch = _db.batch();
        for (var j = i; j < end; j++) {
          batch.update(docs[j].reference, <String, dynamic>{'isRead': true});
        }
        await batch.commit();
      }
    } on FirebaseException catch (e) {
      throw NotificationServiceException(
        mapNotificationError(e),
        code: e.code,
      );
    } on NotificationServiceException {
      rethrow;
    } catch (_) {
      throw const NotificationServiceException(
        'Could not mark all notifications as read. Please try again.',
      );
    }
  }

  /// Deletes a single notification from the current user's notification list.
  Future<void> deleteNotification(String notificationId) async {
    final uid = _requireCurrentUid();
    final trimmedId = notificationId.trim();
    if (trimmedId.isEmpty) {
      throw const NotificationServiceException(
        'Invalid notification ID.',
        code: 'invalid-argument',
      );
    }

    try {
      await _notificationsCollection(uid).doc(trimmedId).delete();
    } on FirebaseException catch (e) {
      throw NotificationServiceException(
        mapNotificationError(e),
        code: e.code,
      );
    } on NotificationServiceException {
      rethrow;
    } catch (_) {
      throw const NotificationServiceException(
        'Could not delete notification. Please try again.',
      );
    }
  }

  List<AppNotification> _sortNotifications(List<AppNotification> items) {
    final sorted = List<AppNotification>.from(items);
    sorted.sort((a, b) {
      final aTime = a.createdAt;
      final bTime = b.createdAt;
      // Pending server timestamps (null) sort newest first.
      if (aTime == null && bTime != null) return -1;
      if (aTime != null && bTime == null) return 1;
      if (aTime != null && bTime != null) {
        final cmp = bTime.compareTo(aTime);
        if (cmp != 0) return cmp;
      }
      return b.notificationId.compareTo(a.notificationId);
    });
    return sorted;
  }

  /// Maps a [FirebaseException] into a clear user-facing error message.
  static String mapNotificationError(FirebaseException e) {
    return switch (e.code) {
      'permission-denied' =>
        'You do not have permission to access these notifications.',
      'not-found' => 'This notification could not be found.',
      'unavailable' =>
        'Notifications are temporarily unavailable. Please check your connection.',
      'unauthenticated' => 'Please sign in to view notifications.',
      _ => e.message?.trim().isNotEmpty == true
          ? e.message!.trim()
          : 'Could not access notifications. Please try again.',
    };
  }
}

/// Provides an optional [NotificationService] down the widget tree so the
/// shared [AppNavigationDrawer] can display a live unread count badge on every
/// authenticated screen without changing individual screen constructors.
class NotificationServiceScope extends InheritedWidget {
  const NotificationServiceScope({
    super.key,
    required this.service,
    required super.child,
  });

  final NotificationService? service;

  static NotificationService? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<NotificationServiceScope>()
        ?.service;
  }

  @override
  bool updateShouldNotify(NotificationServiceScope oldWidget) {
    return service != oldWidget.service;
  }
}
