1. Установил и запустил Minikube
![screen_1](screen_1.png)
2. Установил Kubectl
![screen_2](screen_2.png)
3. Создаю манифест namespace.yaml для namespace с именем homework
![screen_3](screen_3.png)
4. Создаю манифест pod.yaml, который будет:
* Создаваться в namespace homework. За это отвечает 
```
metadata:
  namespace: homework
```
* Будет иметь контейнер, поднимающий веб-сервер на 8000 порту и отдающий содержимое папки /homework внутри этого контейнера. За это отвечает команда
```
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
```
* Будет иметь init-контейнер, скачивающий или генерирующий файл index.html и сохраняющий его в директорию /init. За это отвечает инит-контейнер
```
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
* Будет иметь общий том (volume) для основного и init-контейнера, монтируемый в директорию /homework первого и /init второго. За это отвечает создание общего тома
```
spec:
  volumes:
  - name: homework-volume
    emptyDir: {}
```
Монтирование в основной контейнер
```
    volumeMounts:
    - name: homework-volume
      mountPath: /homework
```

Монтирование в инит-контейнер
```
    volumeMounts:
    - name: homework-volume
      mountPath: "/init"
```

* Будет удалять файл index.html из директории /homework основного контейнера, перед его завершением. За это отвечает lifecycle preStop
```
    lifecycle:
      preStop:
        exec:
          command: ["rm", "-f", "/homework/index.html"]
```