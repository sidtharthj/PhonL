# yt-dlp's Android library looks these up by name, which the release build would otherwise rename or leave out.
-keep class com.yausername.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
-dontwarn org.apache.commons.compress.**
