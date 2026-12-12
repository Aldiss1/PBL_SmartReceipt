# R8 rules for google_mlkit_text_recognition.
#
# The plugin's TextRecognizer.initialize() references the Chinese, Devanagari,
# Japanese and Korean recognizer options, but this app only ships the Latin
# model, so those classes are absent from the classpath. R8 fails the build on
# the missing references unless they are told to be tolerated — the paths are
# never exercised because we never construct those recognizers.
#
# Keep this list in sync with the plugin's reported missing classes; the
# Android Gradle plugin writes the exact set to
# build/app/outputs/mapping/release/missing_rules.txt when it fails.
-dontwarn com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
