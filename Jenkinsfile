// The Job DSL supplies SOURCE_REPO, SOURCE_BRANCH, GITOPS_REPO and ECR_URL.
properties([disableConcurrentBuilds(), pipelineTriggers([pollSCM('H/5 * * * *')])])

podTemplate(serviceAccount: 'jenkins-sa', containers: [
    containerTemplate(name: 'git', image: 'alpine/git:2.47.2',
        command: 'cat', ttyEnabled: true, runAsUser: '1000'),
    containerTemplate(name: 'kaniko', image: 'ghcr.io/osscontainertools/kaniko:debug',
        command: '/busybox/cat', ttyEnabled: true)
]) {
    node(POD_LABEL) {
        timeout(time: 40, unit: 'MINUTES') {
            stage('Checkout Django') {
                dir('source') {
                    def revision = git url: env.SOURCE_REPO, branch: env.SOURCE_BRANCH, poll: true
                    env.IMAGE_TAG = revision.GIT_COMMIT
                    sh 'test -f web/Dockerfile'
                }
            }

            stage('Build and publish') {
                container(name: 'kaniko', shell: '/busybox/sh') {
                    sh '''#!/busybox/sh
                        set -eu
                        export AWS_SDK_LOAD_CONFIG=true AWS_EC2_METADATA_DISABLED=true
                        /kaniko/executor --context="dir://$WORKSPACE/source/web" --dockerfile="$WORKSPACE/source/web/Dockerfile" --destination="$ECR_URL:$IMAGE_TAG"
                    '''
                }
            }

            stage('Update GitOps main') {
                container('git') {
                    withCredentials([gitUsernamePassword(credentialsId: 'gitops-writer', gitToolName: 'Default')]) {
                        sh '''
                            set -eu
                            git clone --single-branch --branch main "$GITOPS_REPO" gitops
                            cd gitops
                            file=charts/django-app/values.yaml
                            test "$(grep -c '^  tag:' "$file")" -eq 1
                            sed -i '/^image:$/,/^[^ ]/s/^  tag:.*/  tag: "'"$IMAGE_TAG"'"/' "$file"
                            grep -Fx "  tag: \\"$IMAGE_TAG\\"" "$file"
                            if ! git diff --quiet -- "$file"; then
                                git add -- "$file"
                                git -c user.name=jenkins -c user.email=jenkins@users.noreply.github.com commit -m "Deploy Django $IMAGE_TAG"
                                git push origin HEAD:main
                            fi
                        '''
                    }
                }
            }
        }
    }
}
