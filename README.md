# skunk-codegen

`skunk-codegen` is a Scala 3 code generator for PostgreSQL database schemas. It introspects your database and generates type-safe Scala code for use with the [skunk](https://typelevel.org/skunk) functional Postgres library.

The generator is written in [Blood](https://blood-lang.org/) and uses its native [`pg` client](https://github.com/anomalyco/blood/tree/HEAD/pkg/pg). It ships as a native command-line binary for generating Scala 3 code from disposable local PostgreSQL databases.

## Features

- **Schema Introspection:** Reads tables, columns, constraints (primary, unique, foreign keys), indexes, and enums from a PostgreSQL database.
- **Code Generation:** Produces Scala case classes, codecs, and table definitions for each table and enum in your schema.
- **Migration Support:** Runs Flyway compatible database migrations.
- **Container Integration:** Can spin up a PostgreSQL container with Docker or Podman for isolated code generation.
- **Customizable:** Supports excluding tables, specifying output/source directories, and customizing package names.

## Usage

Install Docker or Podman for the default container mode. The generator prefers Docker when available and falls back to Podman. Set `CONTAINER_RUNTIME=podman` or `CONTAINER_RUNTIME=docker` to select one explicitly. [Build the executable from source](#build-and-test) to run the Blood version.

```shell
./skunk_codegen \
  -use-docker-image="postgres:17-alpine" \
  -output-dir=my/out/dir \
  -pkg-name=my.package \
  -exclude-tables=table_name_a,table_name_b \
  -source-dir=path/to/db/migrations
```

**Command line arguments:**
- `-output-dir` (required): Output directory for generated Scala files
- `-pkg-name` (required): Scala package name for generated code
- `-source-dir` (required): Directory containing migration SQL files
- `-use-docker-image`: PostgreSQL container image (default: `postgres:17-alpine`)
- `-use-connection`: Connect to a disposable local PostgreSQL server by URI instead of starting a container. The user in the URI must be able to create a temporary database. Connections use plain TCP; the temporary database is dropped after generation.
- `-exclude-tables`: Comma-separated list of tables to exclude
- `-scala-version`: Scala version (default: 3.7.1)
- `-debug`: Enable debug output (`true`/`1` to enable)
- `-force`: Force code generation, ignoring cache (`true`/`1` to enable)

#### Example usage of command line as source generator in [sbt](https://www.scala-sbt.org):

```scala
lazy val myProject = (project in file("."))
  .settings(
    Compile / sourceGenerators += skunkCodeGenTask(
      pkgName = "my.package",
      migrationsDir = file("src") / "main" / "resources" / "db" / "migration",
    )
  )  

def skunkCodeGenTask(
  pkgName: String,
  migrationsDir: File,
  excludeTables: List[String] = Nil,
) = Def.task {
  import sys.process.*
  import scala.jdk.CollectionConverters.*
  import java.nio.file.Files

  val logger    = streams.value.log
  val outDir    = (Compile / sourceManaged).value
  val outPkgDir = outDir / pkgName.split('.').mkString(java.io.File.separator)

  val cmd = List(
    "./path/to/skunk_codegen",
    s"-output-dir=${outDir.getPath()}",
    s"-pkg-name=$pkgName",
    s"-source-dir=${migrationsDir.getPath()}",
    s"-exclude-tables=${excludeTables.mkString(",")}",
    "-force=false",
  ).mkString(" ")

  logger.debug(s"Running skunk code generator with: $cmd")

  val errs = scala.collection.mutable.ListBuffer.empty[String]
  cmd ! ProcessLogger(i => logger.info(s"[Skunk codegen] $i"), e => errs += e) match {
    case 0 => ()
    case c => throw new InterruptedException(s"Failure on code generation:\n${errs.mkString("\n")}")
  }

  Files
    .walk(outPkgDir.toPath)
    .iterator()
    .asScala
    .collect {
      case p if !Files.isDirectory(p) => p.toFile
    }
    .toList
}
```


## Output

- Scala files for each table and enum in the specified package directory.
- Type-safe codecs and helper methods for querying and updating tables.
- Support for array types, nullable columns, and enum mappings.

---

## Build and test

Install the Blood version pinned in [`package.blood`](package.blood), fetch the locked dependencies with `blood pkg fetch`, then run `blood build -o skunk_codegen`. Run `./test.sh` with Scala CLI, Java, and a working Docker or Podman runtime to build the native generator, generate Scala sources, then compile and exercise them against PostgreSQL.

When upgrading Blood, update the `BLOOD_VERSION` environment variable in [the CI workflow](.github/workflows/ci.yml) and the toolchain pin in `package.blood`, then run `blood pkg update` to refresh the lockfile.
