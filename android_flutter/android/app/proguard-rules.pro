# R8 keep rules for 竹子扫描 (Bamboo Scan)
# ML Kit text-recognition plugin references optional language recognizers
# that are not bundled with the Chinese model.
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
