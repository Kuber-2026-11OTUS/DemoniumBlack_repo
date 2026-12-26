1. Создаю манифест pvc.yaml, описывающий PersistentVolumeClaim, запрашивающий хранилище с storageClass по-умолчанию

```
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: homework-pvc
  namespace: homework
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
```

Запущу выполнение манифеста и проверю результат командой ```kubectl get pvc -n homework homework-pvc```:

![screen_1](screen_1.png)

PVC создался, статус Bound означает, что PersistentVolumeClaim успешно нашел том PersistentVolume, хранилище выделено и готово к монтированию в под.

2. Создам манифест cm.yaml для объекта типа configMap, описывающий произвольный набор пар ключ-значение

```
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-nginx
  namespace: homework
data:
  database_credentials: |
    login: postgres
    password: secret
```

Применю манифест и посмотрю результат создания командой ```kubectl get cm -n homework app-nginx```:

![screen_2](screen_2.png)

Если посмотреть описание созданного ConfigMap, можно увидеть указанные в нем значения:

![screen_3](screen_3.png)

3. В манифесте deployment.yaml изменю спецификацию volume типа emptyDir, который монтируется в init и основной контейнер, на pvc, созданный в предыдущем пункте:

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
      volumes:
        - name: homework-storage
          persistentVolumeClaim:
            claimName: homework-pvc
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

Применю обновленный Deployment. Проверю подключение PVC к поду:

![screen_4](screen_4.png)

Подключение успешно.

Также нужно уменьшить количество реплик, чтобы три пода не конфликтовали бы из-за одного файла index.html

4. В манифест deployment.yaml добавлю монтирование ранее созданного configMap как volume к основному контейнеру пода в директорию /homework/conf, так, чтобы его содержимое можно было получить, обратившись по url /conf/file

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

Применяю манифест и проверю результат:

![screen_5](screen_5.png)

Curl работает, записи из ConfigMap отдаются из файла по запрошенному пути.
Для работы пода через доменное имя потребуется воспользоваться командой ```minikube tunnel```.

5. Создам манифест storageClass.yaml описывающий объект типа storageClass с provisioner https://k8s.io/minikube-hostpath и reclaimPolicy Retain

```
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: minikube-storage
provisioner: k8s.io/minikube-hostpath
reclaimPolicy: Retain
```

Применяю манифест и проверю созданный storageClass:

![screen_6](screen_6.png)

StorageClass создался, reclaimPolicy установлен в Retain.

6. Изменю манифест pvc.yaml так, чтобы в нем запрашивалось хранилище созданного storageClass:

```
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: homework-pvc
  namespace: homework
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: minikube-storage
  resources:
    requests:
      storage: 1Gi
```

Для проверки потребуется удалить созданный ранее PVC, так как нельзя у существующего PVC сразу изменить storageClassName.

После удаления PVC, применяю Deployment и PVC. В описании пода Deployment'а видно, что он ожидал создания PVC с именем homework-pvc, который создавался в манифесте pvc.yaml.

![screen_7](screen_7.png)

Также можно проверить, с каким StorageClass создался PVC:

![screen_8](screen_8.png)

StorageClass соответствует тому имени, которое я указал в storageClass.yaml

Также можно проверить, что для PVC политика reclaimPolicy действительно установлена в Retain:

![screen_9](screen_9.png)