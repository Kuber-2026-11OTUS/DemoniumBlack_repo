#!/bin/bash

ca=$(kubectl config view --minify --flatten --raw \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')

token=$(cat token)

cluster=$(kubectl config view --minify \
  -o jsonpath='{.contexts[0].context.cluster}')

server=$(kubectl config view --minify \
  -o jsonpath='{.clusters[0].cluster.server}')

current_context=$(kubectl config current-context)


cat <<EOF > kubeconfig
apiVersion: v1
kind: Config
clusters:
- name: ${cluster}
  cluster:
    certificate-authority-data: ${ca}
    server: ${server}
contexts:
- name: ${current_context}
  context:
    cluster: ${cluster}
    namespace: homework
    user: admin-ns
current-context: ${current_context}
users:
- name: admin-ns
  user:
    token: ${token}
EOF