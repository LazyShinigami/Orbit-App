import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/firestore_collections.dart';
import '../services/pedometer_platform_service.dart';

class FirestorePedometerRepository {
  FirestorePedometerRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Future<void> sync(List<PedometerHistoryDay> days, {User? user}) async {
    final owner = user ?? _auth.currentUser;
    if (owner == null || days.isEmpty) return;
    for (var start = 0; start < days.length; start += 250) {
      final batch = _firestore.batch();
      for (final day in days.skip(start).take(250)) {
        final ref = _firestore
            .collection(FirestoreCollections.pedometer)
            .doc('${owner.uid}_${day.date}');
        batch.set(ref, {
          'ownerUid': owner.uid,
          'ownerEmail': owner.email ?? '',
          'date': day.date,
          'steps': day.steps,
          'distanceMeters': day.distanceMeters,
          'screenTimeMillis': day.screenTimeMillis,
          'stepsAvailable': day.stepsAvailable,
          'distanceAvailable': day.distanceAvailable,
          'screenTimeAvailable': day.screenTimeAvailable,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      await batch.commit();
    }
  }
}
