allprojects {
    repositories {
        google()
        mavenCentral()
        // Hosted CI is rate-limited on this large Robolectric test artifact.
        // Resolve only that module through Maven Central's other hostname.
        exclusiveContent {
            forRepository {
                maven { url = uri("https://repo1.maven.org/maven2") }
            }
            filter {
                includeModule("org.robolectric", "nativeruntime-dist-compat")
            }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
