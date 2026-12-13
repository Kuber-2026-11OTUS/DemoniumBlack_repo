1. Файл манифеста namespace.yaml для создания namespace с именем homework использую из прошлой домашней работы:
```
apiVersion: v1
kind: Namespace
metadata:
  name: homework
  ```
2. Создаю манифест deployment.yaml, который будет создаваться в namespace homework, запускать 3 экземпляра пода, полностью аналогичных по спецификации прошлому ДЗ:
```
apiVersion: apps/v1
kind: Deployment
metadata:
  name: kubernetes-controllers
  namespace: homework
  labels:
    app: my-app
spec:
  selector:
    matchLabels:
      app: nginx
  replicas: 3
  template:
    metadata:
      labels:
        app: nginx
    spec:
      volumes:
        - name: homework-volume
          emptyDir: {}
      containers:
      - name: nginx
        image: nginx:1.30.5
        lifecycle:
          preStop:
            exec:
              command: ["rm", "-f", "/homework/index.html"]
        ports:
        - containerPort: 8000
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
        - name: homework-volume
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
        - name: homework-volume
          mountPath: "/init"
```
Запущу файл на исполнение и проверю количество запущенных подов:
![screen_1](screen_1.png)
Количество запущенных подов соответствует указанному количеству реплик в Deployment.

Удалю один из подов и проверю, запустится ли новая реплика:
![screen_2](screen_2.png)
Запустился новый под и количество реплик вновь стало равно трём.

Отдельно можно проверить количество реплик:
![screen_3](screen_3.png)
Также видно три реплики.
3. Дополню манифест deployment.yaml Readiness пробой, которая будет проверять наличие файла ```/homework/index.html```:
```
        readinessProbe:
          exec:
            command:
            - test
            - -e 
            - /homework/index.html
          initialDelaySeconds: 6
          periodSeconds: 4
```
initialDelaySeconds - количество секунд от старта контейнера до инициализации проб.
periodSeconds - количество секунд задержки между срабатывания проб.

Проверю работу пробы. Для этого удалю из одного из подов файл ```/homework/index.html``` и проверю состояние подов:
![screen_4](screen_4.png)
Один из подов изменил свой статус. А если посмотреть описание пода, то можно будет увидеть ошибку пробы:
![screen_5](screen_5.png)
4. Дополню манифест deployment.yaml стратегией обновления RollingUpdate, настроенной так, что в процессе обновления может быть недоступен максимум 1 под. Начальную версию контейнера nginx буду использовать 1.30.5, дальше буду повышать ее до 1.30.9.
Сама стратегия обновления выглядит так:
```
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 1
      maxSurge: 2
```
Применяю манифест, который повысит версию контейнера nginx:
![screen_6](screen_6.png)
Видно, что стратегия RollingUpdate сработала как указано в манифесте. Недоступным может быть максимум один под. Пока три новых пода, в соответствии с указанным количеством реплик, запускаются, два старых пода продолжают работать.
5. Добавлю в манифест deployment.yaml спецификацию, обеспечивающую запуск подов деплоймента, только на нодах кластера, имеющих метку homework=true. Это будет обеспечено с помощью nodeSelector:
```
      nodeSelector:
        homework: "true"
```
Запущу выполнение манифеста:
![screen_7](screen_7.png)
Видно, что три новых пода ожидают выполнения, но не могут запуститься из-за того, что на ноде запуска манифеста не установлена метка homework=true.
![screen_8](screen_8.png)
Создам на ноде метку homework=true и повторно проверю состояние подов:
![screen_8](screen_9.png)
После установки метка homework=true все три новых пода запустились.