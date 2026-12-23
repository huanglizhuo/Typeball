# Conservative: R8 removes and renames only what nothing outside Kotlin/Java looks up by name.

# JNI. src/main/cpp/rime_jni.cpp links by symbol name, Java_com_clothpath_typeball_data_RimeNative_*,
# so the class and its external methods keep their names. Native code looks up no other app class.
-keep class com.clothpath.typeball.data.RimeNative { *; }

# Manifest and res/xml/method.xml. RootActivity.open() also builds the activity names from strings.
-keep class com.clothpath.typeball.host.RootActivity
-keep class com.clothpath.typeball.host.GuideActivity
-keep class com.clothpath.typeball.host.SettingsActivity
-keep class com.clothpath.typeball.host.TrialActivity
-keep class com.clothpath.typeball.ime.KeyboardService
-keep class androidx.core.content.FileProvider

# Readable crash traces.
-keepattributes SourceFile,LineNumberTable
