allprojects {
    buildscript {
        repositories {
            maven { url = uri("https://maven.aliyun.com/repository/google") }
            maven { url = uri("https://maven.aliyun.com/repository/public") }
            maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
            maven { url = uri("https://storage.flutter-io.cn/download.flutter.io") }
        }
        repositories.all {
            if (this is MavenArtifactRepository) {
                val u = url.toString()
                if (u.contains("dl.google.com/dl/android/maven2")) {
                    setUrl("https://maven.aliyun.com/repository/google")
                } else if (u.contains("repo.maven.apache.org/maven2")) {
                    setUrl("https://maven.aliyun.com/repository/public")
                } else if (u.contains("plugins.gradle.org/m2")) {
                    setUrl("https://maven.aliyun.com/repository/gradle-plugin")
                }
            }
        }
    }
    repositories {
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://storage.flutter-io.cn/download.flutter.io") }
        google()
        mavenCentral()
    }
    repositories.all {
        if (this is MavenArtifactRepository) {
            val u = url.toString()
            if (u.contains("dl.google.com/dl/android/maven2")) {
                setUrl("https://maven.aliyun.com/repository/google")
            } else if (u.contains("repo.maven.apache.org/maven2")) {
                setUrl("https://maven.aliyun.com/repository/public")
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
