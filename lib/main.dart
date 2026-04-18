import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyCOCmjr42WkDwoJSVU6JenA1nK_zoxiZwU",
      appId: "1:461469662190:android:258197f7db9b2af29decff",
      messagingSenderId: "461469662190",
      projectId: "major-fall",
      databaseURL: "https://fallproject01-default-rtdb.asia-southeast1.firebasedatabase.app",
      storageBucket: "major-fall.firebasestorage.app",
    ),
  );
  runApp(const FallDetectionApp());
}