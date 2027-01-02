# spring-testcontainers

## What the Service Does

This service is a library loan management system built with Java 21 and Spring Boot 4.2.1, utilizing PostgreSQL 18 as the database. It manages books and loans with endpoints for creating and retrieving books, and for managing book loans. The service enforces a business rule that a book can have at most one open loan, ensuring that each book is only lent out once at a time.

### Endpoints

- `POST /books`: create a book (201; 409 for a duplicate ISBN).
- `GET /books?query=`: case-insensitive search on title and author (PostgreSQL `ILIKE`).
- `GET /books/{id}`: one book (404 if it does not exist).
- `POST /books/{id}/loans`: lend the book to `memberEmail` (201; 404 if the book does not exist; 409 if it is already lent).
- `POST /loans/{id}/return`: return a loan (200; 404 if the loan does not exist; 409 if it was already returned).

Errors use RFC 9457 `ProblemDetail`. A validation error (400) names the field.

## Why a real database

A real database is essential for testing features that an in-memory database like H2 or an embedded database would not cover. Here are three reasons why:

- **PostgreSQL ILIKE search**: This feature is specific to PostgreSQL and would not be tested in an in-memory database.
- **Partial unique index**: Enforcing a one-open loan per book requires a feature that is not available in in-memory databases.
- **Concurrent inserts racing for the same book**: Testing concurrent operations is crucial for ensuring the system's reliability and performance, which is not possible in an in-memory environment.

## How Testcontainers is wired

- `src/test/java/io/github/albatros46/loans/PostgresTestConfiguration.java` is a `@TestConfiguration` with one `@Bean` annotated `@ServiceConnection`, so Spring Boot points the datasource at the container.
- One shared PostgreSQL container is started once per test JVM (a static field), and every integration test imports the configuration.
- The image is pinned by tag and digest: `postgres:18.7-alpine@sha256:8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5`, declared with `asCompatibleSubstituteFor("postgres")`.
- Ryuk (the Testcontainers resource reaper) stays enabled.
- If Docker is not running, the tests fail with the message "Docker is not available. Start Docker Desktop and run the tests again." They do not skip.

## How to run

To run the project, you need Java 21 and a running Docker engine. Follow these steps:

```bash
./mvnw verify  # Run all tests and the build
./mvnw test -Dtest=MigrationTest  # Run one test class
```

- The first run pulls the pinned PostgreSQL image.
- Apache Maven 3.9.16, started through the Maven Wrapper (wrapper 3.4.0, only-script distribution).
- Build artifact: `target/spring-testcontainers-1.0.0.jar`.
- CI: the GitHub Actions workflow `.github/workflows/tests.yml` runs on push to `main`, on pull requests, on manual dispatch (the `break_db` input runs the migration check that must fail) and weekly.

CI, first runs after v1.0.0: push run green, 18 of 18 tests in a 55 s job. Manual `break_db=true`: red with exactly one failure, `MigrationTest.returnedColumnExists`.

## Test layers

| Layer | Class | Tests |
| --- | --- | --- |
| Migration | MigrationTest | 4 (Flyway applies V1 and V2; both tables exist; the partial unique index exists in pg_indexes; a column check) |
| Repository | BookRepositoryTest | 3 (save and find; ILIKE search finds "Clean Code" for "clean"; search matches the author case-insensitively) |
| Repository | LoanRepositoryTest | 3 (a second open loan is rejected with DataIntegrityViolationException; a returned loan allows a new loan; open loan detection) |
| API | BooksApiTest | 7 (create, lend, return happy path; 400 names the field; 404; 409 for a second open loan; 409 for a duplicate ISBN; search is case-insensitive; 409 for returning twice) |
| Concurrency | LendingConcurrencyTest | 1 (10 threads lend the same book at the same time: exactly one 201 and nine 409, and exactly one open loan row) |

Total: 18 tests.

## Measured numbers

The following are measured execution times for the full suite of 18 tests:

- Cold start (the pinned image was removed from the local Docker cache first, so the run includes the image pull): 86 seconds wall clock
- Warm start (image cached): 50 seconds wall clock

Additional measurements for the `LendingConcurrencyTest`:

- Three consecutive runs: 37 seconds wall clock each
- Includes Maven start-up and Spring context start
- Measured on a Windows machine with Docker Desktop

## Control runs

To check that the tests can fail, these controls were run:

- Docker stopped: MigrationTest fails 4 of 4 with the message "Docker is not available. Start Docker Desktop and run the tests again." (BUILD FAILURE).
- Partial unique index removed from V2__create_loan.sql: LoanRepositoryTest.secondOpenLoanOfSameBookIsRejected fails. The file was restored afterwards.
- The 409 mapping removed from ApiExceptionHandler: 3 of 7 BooksApiTest tests fail (secondOpenLoanIsConflict, duplicateIsbnIsConflict, returningTwiceIsConflict). The file was restored afterwards.
- Run with -Dtc.break=true (the break_db CI input): MigrationTest fails 1 of 4 (the returned_at column check, which expects a column named returned_on).

- Needs Docker
- First run pulls the image
- Slower than mocks or an in-memory database
- Tests what mocks cannot (database rules, SQL dialect, concurrent inserts)

## Contract tests (week 37)

The consumer `consumer/` (group `io.github.albatros46`, version 1.1.0) is a small Java client for this service. Its Pact JVM 4.7.8 tests (`LoanServiceClientPactTest`) describe five interactions: book found, book not found, search by tester, book not lent, book already lent. Running them writes a Pact V4 file to `consumer/target/pacts/`.

The service verifies that file in two ways:

- `LoanServiceContractTest` reads the local folder. It carries the JUnit tag `pact-folder`, which a plain `mvnw verify` excludes, because the folder exists only after the consumer build. Run it with `./mvnw -f consumer/pom.xml verify` and then `./mvnw verify -Dpact.folder.excluded=`. It is skipped when the system property `pactbroker.url` is set.
- `LoanServiceBrokerContractTest` reads the pacts from a Pact Broker and publishes the verification result. It runs only when `pactbroker.url` is set.

Both tests use the same provider states, which set up the database with `TRUNCATE` and explicit ids.

**Local broker flow:** `pact/compose.yaml` starts the open-source Pact Broker (v2.125.0, SQLite, basic auth, port 9292 on 127.0.0.1). `scripts/pact-flow.ps1` runs the whole chain: start broker, consumer tests, publish, provider verification with publishing, `can-i-deploy` for both pacticipants, and `compose down` without `-v`. A normal run ends with `FLOW GREEN` and exit 0. With `PACT_BREAK=1` the consumer expects an extra field `shelfMark` that the provider does not return. The provider turns red and `can-i-deploy` for the consumer answers NO; the script then exits 0 because the red result is the expected outcome. Measured locally: 83 s on a warm broker image, 100 s when the broker image is pulled again.

**CI:** the `contract` job in `.github/workflows/tests.yml` runs the same steps with the broker as a service container. It writes the verdicts to the job summary and uploads the pacts as an artifact. The `pact_break` input of `workflow_dispatch` runs the demo; that job is then expected to end red.

**Coverage and partial runs:** the three provider-verification calls (`Jenkinsfile` "Contract (folder)", the `contract` job in `tests.yml`, and `scripts/pact-flow.ps1`) run only one test class and pass `-Djacoco.skip=true`; each has the comment "contract verification only - coverage is measured by the full verify". A full `verify` never gets that flag, so the JaCoCo minimums always apply to the full suite.

Known limits: the timestamp matcher on `lentAt` falls back because the service returns nanoseconds; the broker logs a parse warning, but all five interactions verify.

CI, first runs after v1.1.0: push run green - `verify` 60 s (19 tests, the broker test skipped by design), `contract` 74 s, `can-i-deploy` yes for both pacticipants. Manual `pact_break=true`: `verify` green, `contract` red with "Actual map is missing the following keys: shelfMark" and `can-i-deploy` no for `front-desk-client`. In that run `loan-service` still gets yes: no consumer version is deployed to production in the fresh broker, so nothing depends on it yet.

## Jenkins (week 38)

Jenkins runs in a local Docker container with configuration as code, ensuring consistent builds. It uses an SSH agent for builds and denies anonymous access for security. The Jenkinsfile in the repository root drives the build process with stages for checkout, consumer build, parallel tests, and a summary. The parallel tests include "Service tests" and "Contract (folder)", each running in separate workspaces to avoid target/ sharing.

Measured builds on a local run show a cold build duration of 147.5 seconds and a warm build of 73.3 seconds. The build process includes 28 passed tests, 1 skipped, and 0 failures. Controls include `BREAK_DB=true` which fails the build with one failure due to `MigrationTest.returnedColumnExists`. Stopping the agent during a build causes a FAILURE after 629 seconds. Each parallel stage publishes its JUnit report in `post { always }`, so a red Maven run still shows the failing test in Jenkins (before that fix the `BREAK_DB` build was red with 0 failed tests in the report). The agent container gets only its SSH public key from `jenkins/.env`, never the admin credentials, because every build runs there.

CI and Jenkins after v1.2.0: GitHub push run green - `verify` 39 s, `contract` 57 s, `jenkins-lint` 39 s (hadolint, controller image build, declarative linter). Jenkins job built from GitHub `main`: SUCCESS in 96.7 s on the first run and 70.1 s warm, 28 passed and 1 skipped; `BREAK_DB=true`: FAILURE in 70.0 s with 27 passed, 1 failed (`MigrationTest.returnedColumnExists`), 1 skipped.

Commands to manage the Jenkins stack include `scripts/jenkins-up.ps1`, `scripts/jenkins-up.sh`, `scripts/jenkins-build.ps1`, `scripts/jenkins-build.sh`, and `scripts/jenkins-down.ps1`. These scripts start and stop the stack, trigger builds, and manage volumes.

A comparison between GitHub Actions and Jenkins highlights the differences in pipeline location, execution environment, secrets handling, exposure, and what needs manual operation.

| Feature                  | GitHub Actions | Jenkins       |
|--------------------------|----------------|---------------|
| Where the pipeline is defined | `.github/workflows/tests.yml` | `Jenkinsfile` |
| Where it runs              | GitHub-hosted runners | Local Docker: controller + SSH agent |
| Secrets                  | Repository and environment secrets | Local files in `jenkins/secrets` (never committed) |
| Exposure                 | Hosted (GitHub-hosted runner) | Local only (127.0.0.1) |
| What you must operate yourself | Repository configuration and secrets management | Local container management and plugin updates |

**Trade-offs:**

- Root-equivalent Docker socket: Allows agent to control the host Docker daemon but increases security risk.
- Host key pinning: Ensures security by restricting SSH access to the agent but limits flexibility.
- Plugin pins: Require manual updates when plugins are updated.
- Local-only: Not accessible from the internet, limiting integration and sharing.

## Quality gate (week 40)

JaCoCo measures line and branch coverage of the service (`pom.xml`; the consumer is not measured). The `check` goal in `verify` fails the build below two minimums: line coverage 90 % and branch coverage 80 %. They were set from the first measurement (line 93.62 %, branch 80.00 %, main class excluded) and rounded down to the next 5 %. The main class `SpringTestcontainersApplication` is excluded from the check, because it only starts Spring and holds no logic.

SonarQube Community Build adds static analysis: duplicated lines, bugs, vulnerabilities, code smells, security hotspots and the maintainability, reliability and security ratings. It runs locally from `sonar/compose.yaml`, and in CI as service containers of the `quality` job. The quality gate `portfolio-gate` judges the overall code, not only new code, because the first analysis has no baseline:

| Condition | Gate |
| --- | --- |
| coverage | at least 90 % |
| duplicated_lines_density | at most 3 % |
| reliability_rating | A |
| security_rating | A |
| sqale_rating (maintainability) | A |

Measured locally on 2027-01-02 (`scripts/quality.sh`, exit 0): coverage 90.7 %, line coverage 91.8 %, branch coverage 80.0 %, duplicated lines 0.0 %, bugs 0, vulnerabilities 0, code smells 0, security hotspots 0 to review, all three ratings A.

Three control runs on scratch copies, not committed, checked that the gate catches real problems:
- (a) coverage below the minimum: JaCoCo check red (line 0.69, branch 0.30, verify exit 1); gate ERROR on coverage 64.5 %.
- (b) a 40-line block copied into a scratch class: gate ERROR on duplicated lines 5.5 % (limit 3 %); coverage also ERROR (48.3 %), because the copies have no tests.
- (c) a planted reliability bug (a `Long` compared with `==`): reliability rating E, gate ERROR; coverage also ERROR (87.4 %), because the new code is untested.

Security hotspots are listed by the scripts and in the CI job summary. None was marked as safe by hand.

Run it locally (Docker Desktop must run):

    scripts/sonar-up.sh      # or scripts/sonar-up.ps1: start SonarQube; first start sets the admin password, the analysis token and the gate
    scripts/quality.sh       # verify, analysis, gate status and measures; --report-only reads the last analysis
    scripts/sonar-down.sh    # stop; without -v, so the data volumes stay

SonarQube avoids a change of `vm.max_map_count` on the host with `-Dnode.store.allow_mmap=false`. Its UI listens only on 127.0.0.1:9000. The admin password and the token are written only to the git-ignored `sonar/.env`.

In CI the job `quality` starts SonarQube and PostgreSQL as service containers, sets the password and token at run time (masked), runs verify and the analysis with `sonar.qualitygate.wait=true`, and uploads the JaCoCo HTML report as artifact `jacoco-report`. The workflow input `quality_break` skips the API test `BooksApiTest`; then the JaCoCo check stops the build first, and the gate is red as well. CI results: see the first run after v1.3.0.

Trade-offs: coverage is not test quality, because a line can be covered without any assertion. The CI SonarQube is ephemeral, so no history is kept between runs. Community Build has no branch analysis.

Licences, read from the artefacts themselves: JaCoCo is EPL-2.0 (its build POM and the SPDX header of the plugin); `sonar-maven-plugin` is LGPL-3.0 (`licenses/LICENSE.txt` in the jar); the SonarQube Community Build image is LGPLv3, but its bundled analyzers are under SSALv1 (`/opt/sonarqube/COPYING` in the image). The project runs the unmodified image and plugin.

## Phase 5 at a glance (weeks 29-40)

Each week of the 52-week QA roadmap has a release in one of two repositories:

| Week | Topic | Repository | Release |
| --- | --- | --- | --- |
| 29 | Docker basics for test automation | Docker_Test_Automation | [v1.0.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.0.0) |
| 30 | Image quality: 52 to 0 vulnerabilities | Docker_Test_Automation | [v1.1.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.1.0) |
| 31 | Selenium Grid with Docker Compose | Docker_Test_Automation | [v1.2.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.2.0) |
| 32 | GitHub Actions in depth | Docker_Test_Automation | [v1.3.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.3.0) |
| 33 | Test reporting with Allure | Docker_Test_Automation | [v1.4.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.4.0) |
| 34 | Performance testing with Gatling | Docker_Test_Automation | [v1.5.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.5.0) |
| 35 | Security testing with OWASP ZAP and Trivy | Docker_Test_Automation | [v1.6.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.6.0) |
| 36 | Integration tests with Testcontainers | Spring_Testcontainers | [v1.0.0](https://github.com/Albatros46/Spring_Testcontainers/releases/tag/v1.0.0) |
| 37 | Contract tests with Pact | Spring_Testcontainers | [v1.1.0](https://github.com/Albatros46/Spring_Testcontainers/releases/tag/v1.1.0) |
| 38 | Jenkins pipeline | Spring_Testcontainers | [v1.2.0](https://github.com/Albatros46/Spring_Testcontainers/releases/tag/v1.2.0) |
| 39 | Selenium Grid on Kubernetes | Docker_Test_Automation | [v1.7.0](https://github.com/Albatros46/Docker_Test_Automation/releases/tag/v1.7.0) |
| 40 | SonarQube, JaCoCo and one quality gate | Spring_Testcontainers | [v1.3.0](https://github.com/Albatros46/Spring_Testcontainers/releases/tag/v1.3.0) |

## Project layout

The repository (generated from `git ls-files`):

```
.
├── consumer/            (Pact consumer, Java client + Pact tests)
├── Jenkinsfile          (Jenkins pipeline: consumer, service and contract stages)
├── jenkins/             (local Jenkins: compose.yaml, Dockerfiles, plugins.txt, casc/, init.groovy.d/)
├── pact/
│   └── compose.yaml     (local Pact Broker)
├── sonar/               (local SonarQube: compose.yaml, .env.example)
├── .github/
│   ├── workflows/
│   │   └── tests.yml
│   └── dependabot.yml
├── .mvn/
│   ├── wrapper/
│   │   └── maven-wrapper.properties
│   └── maven.config
├── scripts/
│   ├── jenkins-build.ps1
│   ├── jenkins-build.sh
│   ├── jenkins-down.ps1
│   ├── jenkins-down.sh
│   ├── jenkins-up.ps1
│   ├── jenkins-up.sh
│   ├── quality.ps1
│   ├── quality.sh
│   ├── sonar-down.ps1
│   ├── sonar-down.sh
│   ├── sonar-up.ps1
│   ├── sonar-up.sh
│   └── summarize_tests.py
├── src/
│   ├── main/
│   │   ├── java/
│   │   │   └── io/
│   │   │       └── github/
│   │   │           └── albatros46/
│   │   │               └── loans/
│   │   │                   ├── domain/
│   │   │                   │   ├── Book.java
│   │   │                   │   └── Loan.java
│   │   │                   ├── error/
│   │   │                   │   ├── BookAlreadyLentException.java
│   │   │                   │   ├── BookNotFoundException.java
│   │   │                   │   ├── DuplicateIsbnException.java
│   │   │                   │   ├── LoanAlreadyReturnedException.java
│   │   │                   │   └── LoanNotFoundException.java
│   │   │                   ├── repository/
│   │   │                   │   ├── BookRepository.java
│   │   │                   │   └── LoanRepository.java
│   │   │                   ├── service/
│   │   │                   │   ├── BookService.java
│   │   │                   │   └── LoanService.java
│   │   │                   ├── web/
│   │   │                   │   ├── ApiExceptionHandler.java
│   │   │                   │   ├── BookController.java
│   │   │                   │   ├── BookResponse.java
│   │   │                   │   ├── CreateBookRequest.java
│   │   │                   │   ├── LendBookRequest.java
│   │   │                   │   ├── LoanController.java
│   │   │                   │   └── LoanResponse.java
│   │   │                   └── SpringTestcontainersApplication.java
│   │   └── resources/
│   │       ├── db/
│   │       │   └── migration/
│   │       │       ├── V1__create_book.sql
│   │       │       └── V2__create_loan.sql
│   │       └── application.yml
│   └── test/
│       └── java/
│           └── io/
│               └── github/
│                   └── albatros46/
│                       └── loans/
│                           ├── BookRepositoryTest.java
│                           ├── BooksApiTest.java
│                           ├── LendingConcurrencyTest.java
│                           ├── LoanRepositoryTest.java
│                           ├── MigrationTest.java
│                           └── PostgresTestConfiguration.java
├── .gitignore
├── mvnw
├── mvnw.cmd
└── pom.xml
```

## Next
Phase 6 starts with week 41. Its topic is not chosen yet; it will be planned before that week's task.
