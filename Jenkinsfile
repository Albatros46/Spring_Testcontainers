pipeline {
    agent { label 'docker' }
    options {
        timeout(time: 30, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '20'))
        timestamps()
        disableConcurrentBuilds()
    }
    parameters {
        booleanParam(name: 'BREAK_DB', defaultValue: false, description: 'Run the migration test expecting a missing column (must fail)')
    }
    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }
        stage('Consumer') {
            steps {
                sh 'chmod +x mvnw consumer/mvnw 2>/dev/null || true'
                sh './mvnw -B -f consumer/pom.xml clean verify'
                stash name: 'src', includes: '**/*'
            }
        }
        stage('Parallel tests') {
            failFast false
            parallel {
                stage('Service tests') {
                    steps {
                        ws("${env.WORKSPACE}@2") {
                            unstash 'src'
                            sh 'chmod +x mvnw'
                            sh "./mvnw -B verify${params.BREAK_DB ? ' -Dtc.break=true' : ''}"
                        }
                    }
                    post {
                        // in post, so a failing Maven run still publishes the report that names the failing test
                        always {
                            ws("${env.WORKSPACE}@2") {
                                junit allowEmptyResults: false, testResults: 'target/surefire-reports/*.xml'
                            }
                        }
                    }
                }
                stage('Contract (folder)') {
                    steps {
                        ws("${env.WORKSPACE}@3") {
                            unstash 'src'
                            sh 'chmod +x mvnw'
                            // contract verification only - coverage is measured by the full verify
                            sh './mvnw -B verify -Djacoco.skip=true -Dpact.folder.excluded= -Dtest=LoanServiceContractTest -Dsurefire.failIfNoSpecifiedTests=false'
                        }
                    }
                    post {
                        always {
                            ws("${env.WORKSPACE}@3") {
                                junit allowEmptyResults: false, testResults: 'target/surefire-reports/*.xml'
                            }
                        }
                    }
                }
            }
        }
        stage('Summary') {
            steps {
                sh 'echo "Parallel branches finished; see the junit results of both branches."'
            }
        }
    }
    post {
        always {
            junit allowEmptyResults: false, testResults: '**/target/surefire-reports/*.xml'
            archiveArtifacts artifacts: 'consumer/target/pacts/*.json', allowEmptyArchive: true
        }
    }
}
