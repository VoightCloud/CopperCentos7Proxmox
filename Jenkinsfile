def epoch
def ksisoname
def templateName
def password
def hash

podTemplate(label: "build",
        containers: [
                containerTemplate(name: 'packer-terraform',
                        image: 'voight/packer-terraform:1.1',
                        alwaysPullImage: false,
                        ttyEnabled: true,
                        privileged: true,
                        command: 'cat'),
                containerTemplate(name: 'jnlp', image: 'jenkins/inbound-agent:latest-jdk11', args: '${computer.jnlpmac} ${computer.name}')
        ]) {
    node('build') {
        stage('Build') {
            container('packer-terraform') {
                ansiColor('xterm') {

                    def scmVars = checkout([
                            $class           : 'GitSCM',
                            userRemoteConfigs: scm.userRemoteConfigs,
                            branches         : scm.branches,
                            extensions       : scm.extensions
                    ])

                    withCredentials([usernamePassword(credentialsId: 'proxmox_token', passwordVariable: 'packer_token', usernameVariable: 'packer_username')]) {
                        try {
                            dir('packer') {
                                epoch = sh(returnStdout: true, script: "date +%s").trim()
                                ksisoname = "ks-proxmox-${epoch}.iso"
                                templateName = "copper-almalinux10-${epoch}"
                                password = sh(returnStdout: true, script: "openssl rand -base64 9").trim()
                                hash = sh(returnStdout: true, script: "openssl passwd -6 ${password}").trim()

                                // Get the encrypted password inserted
                                sh "sed -i -E 's|\\-\\-password=(.*)|--password=${hash}|g' http/ks.cfg"

                                // Create a CDROM ISO for the kickstart
                                sh "mkisofs -o ${ksisoname} http"
                                ksisochecksum = "sha256:" + sh(returnStdout: true, script: "sha256sum ${ksisoname}").split("\\s")[0]

                                // Upload the kickstart CDROM.
                                // \$packer_username / \$packer_token are expanded by the
                                // shell from the environment that withCredentials sets,
                                // not by Groovy, so the secret never enters a Groovy string.
                                sh "curl -k -s -X POST https://192.168.137.7:8006/api2/json/nodes/ugli/storage/local/upload -H 'Authorization: PVEAPIToken=\$packer_username=\$packer_token' -F 'content=iso' -F 'filename=@${ksisoname}'"

                                // Clean up our encrypted password
                                sh "sed -i -E 's|\\-\\-password=(.*)|--password=randpass|g' http/ks.cfg"

                                // Build the new image
                                withEnv(["KSISONAME=${ksisoname}", "KSISOCHECKSUM=${ksisochecksum}", "TEMPLATENAME=${templateName}", "PASSWORD=${password}"]) {
                                    sh "packer init proxmox.pkr.hcl"
                                    sh "packer build --force proxmox.pkr.hcl"
                                }

                                // Clean up the old ISO file
                                sh "rm ${ksisoname}"
//                                sh "curl -k -s -X DELETE https://192.168.137.7:8006/api2/json/nodes/ugli/storage/local/content/local:iso/${ksisoname} -H 'Authorization: PVEAPIToken=\$packer_username=\$packer_token'"
                            }
                        } finally {
                            // Restore the placeholder even if the build failed, so a
                            // half-written password hash never survives in the repo.
                            sh "sed -i -E 's|\\-\\-password=(.*)|--password=randpass|g' packer/http/ks.cfg"
                            sh "curl -k -s -X DELETE https://192.168.137.7:8006/api2/json/nodes/ugli/storage/local/content/local:iso/${ksisoname} -H 'Authorization: PVEAPIToken=\$packer_username=\$packer_token'"
                        }
                    }
                }
            }
        }
    }
}





