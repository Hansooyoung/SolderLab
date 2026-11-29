# Keep Java metadata & annotations
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# App entry point & custom platform bridges
-keep class com.solderlab.app.** { *; }

# Flutter Engine core JNI callbacks (avoid wildcarding entire io.flutter.**)
-keep class io.flutter.embedding.engine.FlutterJNI { *; }
-keep class io.flutter.view.FlutterCallbackInformation { *; }
-keep class io.flutter.plugin.common.** { *; }

# Sqflite Android reflection
-keep class com.tekartik.sqflite.** { *; }

# CameraX Flutter plugin Pigeon bridge classes (allow AndroidX CameraX libraries to shrink)
-keep class io.flutter.plugins.camerax.CameraAndroidCameraxPlugin { *; }
-keep class io.flutter.plugins.camerax.** { <init>(...); }

# Suppress non-critical R8 library warnings
-dontwarn io.flutter.embedding.**
-dontwarn androidx.camera.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
