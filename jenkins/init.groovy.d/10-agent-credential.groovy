// Creates the SSH credential "docker-agent-key" from the mounted file /run/secrets/agent_key.
// The key is read at start-up and never written into the repository or the image.
// Why not in JCasC: the ssh-credentials plugin in this LTS does not register its
// FileOnMasterPrivateKeySource under a configuration-as-code symbol (checked in the jar).
import jenkins.model.Jenkins
import com.cloudbees.plugins.credentials.CredentialsProvider
import com.cloudbees.plugins.credentials.CredentialsScope
import com.cloudbees.plugins.credentials.domains.Domain
import com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey

def id = 'docker-agent-key'
def keyFile = new File('/run/secrets/agent_key')
def store = Jenkins.instance.getExtensionList('com.cloudbees.plugins.credentials.SystemCredentialsProvider')[0].getStore()
def existing = CredentialsProvider.lookupCredentials(BasicSSHUserPrivateKey, Jenkins.instance, null, null).find { it.id == id }
if (existing == null && keyFile.isFile()) {
    def cred = new BasicSSHUserPrivateKey(CredentialsScope.SYSTEM, id, 'jenkins',
        new BasicSSHUserPrivateKey.DirectEntryPrivateKeySource(keyFile.text), '', 'SSH key of docker-agent')
    store.addCredentials(Domain.global(), cred)
    println('sta: created credential ' + id)
} else {
    println('sta: credential ' + id + ' present=' + (existing != null) + ' keyFile=' + keyFile.isFile())
}