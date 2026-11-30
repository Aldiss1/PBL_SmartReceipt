# ML Kit text recognition optionally references script-specific recognizers
# (Chinese, Devanagari, Japanese, Korean) that are not bundled in this app.
# The app only uses the Latin recognizer, so suppress R8 missing-class errors.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
