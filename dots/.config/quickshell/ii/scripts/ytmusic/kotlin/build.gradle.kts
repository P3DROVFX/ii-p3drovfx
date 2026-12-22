plugins {
    kotlin("jvm") version "2.4.21"
    application
}

repositories {
    mavenCentral()
    maven("https://jitpack.io") { content { includeGroup("com.github.MetrolistGroup.innertubex"); includeGroup("com.github.MetrolistGroup.quackjs") } }
}

dependencies {
    implementation("com.github.MetrolistGroup.innertubex:innertubex:v0.14.0")
    implementation("io.ktor:ktor-client-java:3.6.0")
    implementation("io.ktor:ktor-client-content-negotiation:3.6.0")
    implementation("io.ktor:ktor-serialization-kotlinx-json:3.6.0")
    implementation("org.slf4j:slf4j-nop:2.0.17")
    testImplementation(kotlin("test"))
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21) } }
java { targetCompatibility = JavaVersion.VERSION_21 }
application { mainClass.set("MainKt") }
