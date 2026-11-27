plugins {
    java
    alias(libs.plugins.spring.boot)
}

kotlin { jvmToolchain(21) }

dependencies {
    implementation(project(":libs:core"))
    implementation(libs.jackson.databind)
}
