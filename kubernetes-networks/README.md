1. Изменю readiness-пробу в манифесте deployment.yaml, так, чтобы она проверяла URL /index.html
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
  replicas: 3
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
        - name: homework-volume
          emptyDir: {}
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
      nodeSelector:
        homework: "true"
```
Запущу выполнение манифеста и проверю результат командой ```kubectl describe deployments.apps -n homework kubernetes-networks```:
![screen_1](screen_1.png)
Readiness проба изменилась.

2. Создам манифест service.yaml, который описывающий сервис типа ClusterIP, который будет направлять трафик на поды, управляемые deployment:


```
kind: Service
apiVersion: v1
metadata:
  name: service-nginx
  namespace: homework
spec:
  selector:
    app: nginx
  ports:
  - port: 80
    targetPort: 8000
  type: ClusterIP
```
Применю манифест и посмотрю его описание командой ```kubectl describe service -n homework service-nginx```:
![screen_2](screen_2.png)

Проверю работу сервиса с типом ClusterIP. Для этого из другого пода обращусь на IP адрес сервиса 10.110.69.145 и порт 80:
![screen_3](screen_3.png)
Ответ на запрос вернулся с пода, который отдает html страницу по порту 8000.

3. Установлю в minikube контроллер Traefik через helm по руководству с сайта Traefik:
![screen_4](screen_4.png)

Также установлю Gateway API:

![screen_5](screen_5.png)

4. Создаю манифест gateway.yaml в котором опишу объект Gateway с одним listener с протоколом HTTP и явным разрешением доступа ко всем namesapces:

```
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: gateway-nginx
  namespace: homework
spec:
  gatewayClassName: traefik
  listeners:
  - name: http
    port: 8000
    protocol: HTTP
    allowedRoutes:
      namespaces:
        from: All
```

Применяю манифест и проверю состояние Gateway:

![screen_6](screen_6.png)

PROGRAMMED: True означает, что контроллер Traefik применил конфигурацию ресурса Gateway и шлюз готов принимать трафик.

5. Создаю манифест httpRoute.yaml в котором опишу объект HTTPRoute направляющий все http запросы к хосту homework.otus на ранее созданный сервис.

```
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: route-nginx
  namespace: homework
spec:
  parentRefs:
    - name: gateway-nginx
      namespace: homework
  hostnames:
    - homework.otus
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /
    backendRefs:
    - name: service-nginx
      port: 80
```

Применяю манифест и для проверки буду использовать команду ```minikube tunnel```, которая пробрасывает сетевой маршрут с хоста в кластер Minikube чтобы сервисы получали доступный внешний IP.

![screen_7](screen_7.png)

В другой консоли проверяю статус сервисов и получу внешний IP кластера:

![screen_8](screen_8.png)

После получения внешнего IP, создаю запись 10.110.254.247 homework.otus в /etc/hosts и могу обращаться к подам через внешний IP:

![screen_9](screen_9.png)

6. Доработаю манифест httpRoute.yaml, добавив в него rewrite-правило так, чтобы обращение по адресу http://homework.otus/homepage форвардилось на http://homework.otus/index.html:

```
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: route-nginx
  namespace: homework
spec:
  parentRefs:
    - name: gateway-nginx
      namespace: homework
  hostnames:
    - homework.otus
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /
    backendRefs:
    - name: service-nginx
      port: 80
  - matches:
    - path:
        type: PathPrefix
        value: /homepage
    backendRefs:
    - name: service-nginx
      port: 80
    filters:
    - type: URLRewrite
      urlRewrite:
        path:
          replacePrefixMatch: /index.html
          type: ReplacePrefixMatch
```
Применю манифест и проверю, что будет отдаваться по трём эндпоинтам:
![screen_10](screen_10.png)

Отдается страница из пода по всем трём конечным точкам.