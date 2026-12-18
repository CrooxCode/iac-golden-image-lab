// Golden image -> hardened, audited VMs. One declarative pipeline (task brief).
pipeline {
  agent any
  options { timestamps(); disableConcurrentBuilds(); timeout(time: 90, unit: 'MINUTES') }

  parameters {
    string(name: 'IMAGE_VERSION', defaultValue: '0.3', description: 'Golden image version')
    booleanParam(name: 'BUILD_IMAGE', defaultValue: false, description: 'Rebuild the image with Packer (~10 min). Off = reuse the image already in the pool')
  }

  environment {
    PATH = "/opt/ci-venv/bin:/usr/local/bin:${env.PATH}"       // shared CI tools
    LIBVIRT_DEFAULT_URI = 'qemu:///system'
    LIBGUESTFS_BACKEND = 'direct'
    POOL = '/home/libvirt/lab'
    IMAGE = "alma10-golden-v${params.IMAGE_VERSION}.qcow2"
    ANSIBLE_COLLECTIONS_PATH = "${env.WORKSPACE}/.collections"  // dependencies stay inside this build
    TF_VAR_image_version = "${params.IMAGE_VERSION}"
  }

  stages {
    stage('Dependencies') {        // pinned Lockdown role + collections from requirements.yml
      steps {
        dir('06-ansible') {
          sh 'ansible-galaxy role install -r requirements.yml -p roles/ --force'
          sh 'ansible-galaxy collection install -r requirements.yml -p "$ANSIBLE_COLLECTIONS_PATH"'
        }
      }
    }

    stage('Lint') {                // the same hooks as on every commit; any failure stops the pipeline
      steps { sh 'pre-commit run --all-files --show-diff-on-failure' }
    }

    stage('Code security') {
      steps {
        sh 'mkdir -p reports && gitleaks git . --report-format json --report-path reports/gitleaks.json'
        sh 'checkov -d 06-ansible --framework ansible --compact --quiet --skip-path roles/rhel10cis --skip-path .ansible'
        sh 'checkov -d 04-terraform --framework terraform --compact --quiet'
      }
    }

    stage('Destroy old VMs') {     // frees RAM for Packer and always starts from zero
      steps {
        withCredentials([string(credentialsId: 'tf-ansible-pw-hash', variable: 'TF_VAR_ansible_password_hash')]) {
          dir('04-terraform') {
            sh 'virsh start vm-a || true; virsh start vm-b || true; sleep 40'   // stopped VMs have no IP (seen today)
            sh 'terraform init -input=false && terraform destroy -auto-approve -input=false'
          }
        }
      }
    }

    stage('Build golden image') {
      when { expression { params.BUILD_IMAGE } }
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'vm-ssh-key', keyFileVariable: 'VM_KEY')]) {
          dir('03-packer') {
            sh 'rm -rf output-alma10-v$IMAGE_VERSION && packer init . && packer validate -var version=$IMAGE_VERSION -var ssh_key=$VM_KEY .'
            sh 'packer build -var version=$IMAGE_VERSION -var ssh_key=$VM_KEY .'
            sh 'cp -f output-alma10-v$IMAGE_VERSION/$IMAGE $POOL/ && virsh pool-refresh lab'
          }
        }
      }
    }

    stage('SBOM + vulnerability gate') {
      steps {
        sh '''
          rm -rf sbom-root && mkdir -p sbom-root/usr/lib/sysimage
          virt-copy-out -a $POOL/$IMAGE /usr/lib/sysimage/rpm sbom-root/usr/lib/sysimage/
          syft dir:sbom-root --source-name alma10-golden --source-version $IMAGE_VERSION \
            -o cyclonedx-json=reports/sbom-alma10-golden-v$IMAGE_VERSION.cdx.json
          grype sbom:reports/sbom-alma10-golden-v$IMAGE_VERSION.cdx.json --distro almalinux:10 \
            --only-fixed --fail-on high -o json > reports/grype-alma10-golden-v$IMAGE_VERSION.json
        '''
      }
    }

    stage('Deploy VMs') {
      steps {
        withCredentials([string(credentialsId: 'tf-ansible-pw-hash', variable: 'TF_VAR_ansible_password_hash')]) {
          dir('04-terraform') { sh 'terraform apply -auto-approve -input=false' }   // also writes the inventory
        }
      }
    }

    stage('Harden + audit') {
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'vm-ssh-key', keyFileVariable: 'VM_KEY'),
                         string(credentialsId: 'ansible-become-pass', variable: 'BECOME_PASS')]) {
          dir('06-ansible') {
            sh '''#!/bin/bash
              set -euo pipefail
              umask 077; printf '%s' "$BECOME_PASS" > "$WORKSPACE_TMP/become"    # private file, removed in post
              A="--private-key $VM_KEY --become-password-file $WORKSPACE_TMP/become"
              ansible lab $A -m wait_for_connection -a timeout=300
              ansible lab $A -b -m command -a 'cloud-init status --wait'
              ansible-playbook harden.yml $A
              ansible lab $A -b -m reboot
              ansible-playbook audit.yml $A                                     # fails below 90%
            '''
          }
        }
      }
    }
  }

  post {
    always {
      archiveArtifacts artifacts: 'reports/**', allowEmptyArchive: true, fingerprint: true
      sh 'rm -f "$WORKSPACE_TMP/become"; rm -rf sbom-root'
      deleteDir()                  // clean workspace; TF state lives in /var/lib/terraform-state, not here
    }
  }
}
