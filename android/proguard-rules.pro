# background_geolocation ProGuard / R8 keep rules
-keepnames class com.fluttercandies.background_geolocation.BackgroundGeolocationPlugin
-keep class !com.fluttercandies.**.R, !com.fluttercandies.**.R$*, com.fluttercandies.background_geolocation.** { *; }
-dontwarn com.fluttercandies.background_geolocation.**

# OkHttp3
-dontwarn okio.**
-dontwarn okhttp3.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-keepnames class okhttp3.internal.publicsuffix.PublicSuffixDatabase

# LifecycleObserver
-keep class androidx.lifecycle.FullLifecycleObserver
