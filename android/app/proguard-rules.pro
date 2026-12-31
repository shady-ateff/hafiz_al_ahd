-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Keep generic signatures & annotations for Gson / Kotlin serialization / reflection
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class * extends com.google.gson.reflect.TypeToken { *; }

# Keep home_widget dynamic Class.forName target, native receivers & Focus Mode classes
-keep class com.shadyatef.hafiz_alahd.PrayerWidgetProvider { *; }
-keep class com.shadyatef.hafiz_alahd.PrayerUpdateReceiver { *; }
-keep class com.shadyatef.hafiz_alahd.focus_poc.** { *; }
-keep class es.antonborri.home_widget.** { *; }

# Keep audio / alarm background service entry points
-keep class com.ryanheise.audioservice.** { *; }
-keep class dev.fluttercommunity.plus.androidalarmmanager.** { *; }