1. Создаю манифест serviceaccount.yaml, который создаст service account с именем  monitoring и даст ему доступ к эндпоинту /metrics кластера

```
apiVersion: v1
kind: ServiceAccount
metadata:
  name: monitoring
  namespace: homework

---

apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: monitoring-role
rules:
- nonResourceURLs: ["/metrics"]
  verbs: ["get"]

---

apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: monitoring
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: monitoring-role
subjects:
- kind: ServiceAccount
  name: monitoring
  namespace: homework
```

Запущу выполнение манифеста и проверю результат:

![screen_1](screen_1.png)

Создан ServiceAccount monitoring в namespace homework и ClusterRole monitoring-role, предоставляющая право GET на эндпоинт /metrics кластера. Через ClusterRoleBinding monitoring данная роль назначена сервисному аккаунту.

Проверю, смогу ли я получить доступ к эндпоинту /metrics:

![screen_2](screen_2.png)

Доступ предоставлен.

2. Изменю манифест deployment так, чтобы поды запускались под service account monitoring. Это обеспечивается добавлением строки ```serviceAccountName: monitoring``` в спецификацию подов:

```
apiVersion: apps/v1
kind: Deployment
metadata:
  name: kubernetes-networks
  namespace: homework
  labels:
    app: my-app
spec:
  selector:
    matchLabels:
      app: nginx
  replicas: 1
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 1
      maxSurge: 2
  template:
    metadata:
      labels:
        app: nginx
    spec:
      serviceAccountName: monitoring
      volumes:
        - name: homework-storage
          persistentVolumeClaim:
            claimName: homework-pvc
        - name: homework-configmap
          configMap:
            name: app-nginx
            items:
            - key: database_credentials
              path: file
      containers:
      - name: nginx
        image: nginx:1.30.9
        lifecycle:
          preStop:
            exec:
              command: ["rm", "-f", "/homework/index.html"]
        ports:
        - containerPort: 8000
        readinessProbe:
          httpGet:
            path: /index.html
            port: 8000
          initialDelaySeconds: 6
          periodSeconds: 4
        command: ["/bin/sh", "-c"]
        args:
          - |
            cat > /etc/nginx/conf.d/default.conf <<EOF
            server {
                listen 8000;
                root /homework;
                index index.html;
            }
            EOF
            exec nginx -g 'daemon off;'
        volumeMounts:
        - name: homework-storage
          mountPath: /homework
        - name: homework-configmap
          mountPath: /homework/conf/
      initContainers:
      - name: html-generator
        image: busybox:1.36
        command: ["/bin/sh", "-c"]
        args:
          - |
            echo "Generating HTML..."
            cat <<EOF > /init/index.html
            <html>
              <body>
                <h1>app_name: my-service</h1>
                <p>environment: production</p>
              </body>
            </html>
            EOF
            echo "HTML page successfully generated."      
        volumeMounts:
        - name: homework-storage
          mountPath: "/init"
      nodeSelector:
        homework: "true"
```

Применю манифест и посмотрю описание запущенного deployment:

![screen_3](screen_3.png)

В описании видно, что поды deployment используют ```Service Account:  monitoring```.
Также если посмотреть описание пода, то можно найти параметр ```Mounts: /var/run/secrets/kubernetes.io/serviceaccount from kube-api-access-ls7dr (ro)```  директорию с токеном ServiceAccount, CA-сертификатом и именем namespace:

![screen_4](screen_4.png)

Перейду в под, задам переменные и выполню запрос для просмотра метрик кластера:

![screen_5](screen_5.png)

Запрос выполняется, метрики Kubernetes API-сервера доступны.

3. В namespace homework создам service account с именем cd и дам ему роль с именем admin-ns в рамках namespace homework. Роль с именем admin является созданной по умолчанию и дает права на весь кластер, поэтому использую другое имя роли.

```
apiVersion: v1
kind: ServiceAccount
metadata:
  name: cd
  namespace: homework

---

apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: admin-ns
  namespace: homework
rules:
  - apiGroups: [""]
    resources:
    - services
    - endpoints
    - pods
    - secrets
    - configmaps
    verbs: ["get", "list", "watch", "delete", "create", "patch", "update"]
---

apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: admin-ns
  namespace: homework
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: admin-ns
subjects:
- kind: ServiceAccount
  name: cd
  namespace: homework
```

Роль admin-ns будет иметь только определенный набор доступа к ресурсам namespace и определенный набор разрешенных действий.

Весь набор ресурсов namespace можно посмотреть командой ```kubectl api-resources --namespaced=true```

Выполню манифест и проверю, что может выполнять созданный ServiceAccount с именем cd:

![screen_6](screen_6.png)

Назначенные права соответствуют манифесту. Если посмотреть в namespace default, то увидим, что сервисному аккаунту доступны только стандартные разрешения Kubernetes. Административные права на ресурсы этого namespace отсутствуют.:

![screen_7](screen_7.png)

4. Для создания kubeconfig для service account с именем cd потребуется создать token. Сразу буду создавать его командой ```kubectl create token cd -n homework --duration=24h > token```, которая установит его время действия равное 1 дню и запишет в файл.

Также для создания kubeconfig для service account с именем cd потребуется узнать следующие значения:

**CA-сертификат Kubernetes API.** Узнать его можно командой ```kubectl config view --minify --flatten --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}'```.

**Имя кластера.** Узнать его можно командой ```cluster=$(kubectl config view --minify -o jsonpath='{.contexts[0].context.cluster}')```.

**Адрес кластера.** Узнать его можно командой ```server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')```.

**Имя текущего контекста.** Узнать его можно командой ```kubectl config current-context```.

Создавать kubeconfig буду используя bash-скрипт, который запишет конфиг в файл:

```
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
```

Проверю авторизацию:

![screen_8](screen_8.png)

Получили service account с именем cd в namespace homework. Также проверю доступ к namespace homework и default, для которого не было указано разрешений:

![screen_9](screen_9.png)

Созданный kubeconfig работает верно.

5. Модифицирую deployment, чтобы в процессе запуска pod происходило обращение к эндпоинту /metrics кластера, результат ответа сохранялся бы в файл metrics.html и содержимое этого файла можно было бы получить при обращении по адресу /metrics.html сервиса.

Для этого добавлю init-контейнер curl, который при запуске будет обращаться к эндпоинту /metrics с помощью команды ```curl --cacert /var/run/secrets/kubernetes.io/serviceaccount/ca.crt -H "Authorization: Bearer $(cat /var/run/secrets/kubernetes.io/serviceaccount/token)" https://kubernetes.default.svc/metrics > /init/metrics.html```, которая запишет вывод в файл metrics.html

Проверю наличие файла в поде:

![screen_10](screen_10.png)

Файл в поде присутствует, nginx на запрос метрик отвечает. Также можно запустить ```minikube tunnel``` и проверить, откроются ли метрики по внешнему адресу кластера:

![screen_11](screen_11.png)

Метрики также доступны снаружи пода.