# Tier 3. DevOps CI/CD

## Homework for Topic 4 - Docker

### Deployment

This setup runs Django with Gunicorn behind Nginx. Start Docker with Linux containers and Docker Compose v2. Host ports 80 and 8000 must be available. PostgreSQL is reachable inside the Compose network at `db:5432`.

1. Clone the repository and switch to the `lesson-4` branch.

```bash
git clone https://github.com/Coffee-2-Go/goit-microservice-project
cd goit-microservice-project
git checkout lesson-4
```

2. Create `.env` from the local development example.

```bash
cp .env.example .env
```

3. Build and start the stack, then apply the database migrations. Compose waits for PostgreSQL to accept connections before starting Django. The web container collects static files before starting Gunicorn, and Nginx serves them at `/static/`.

```bash
docker compose up -d --build
docker compose exec web python manage.py migrate
```

![DBeaver](./readme-img/dbeaver.png)

4. Open [the application](http://localhost/). Create a superuser once to sign in to [Django admin](http://localhost/admin/).

![Django](./readme-img/django.png)

```bash
docker compose exec web python manage.py createsuperuser
```

![Admin](./readme-img/admin.png)

5. Stop the stack. PostgreSQL data stays in the named volume.

```bash
docker compose down
```

### Technical task

This task will not only consolidate Docker's knowledge, but also prepare for the construction of complex infrastructures in future topics.

#### Task description

1. Create your own project that includes:

- **Django** - for a web application.
- **PostgreSQL** - for data storage.
- **Nginx** - for processing requests.

2. Use the Docker and Docker Compose to Containerization of All Services.

3. Upload the project into your repository on GitHub.

#### Steps to complete the task

1. **Create a Django project structure in Docker**

- Initialize the new Django project (the name of the project of your choice).
- Set up **PostgreSQL as a database**.
- **Add Nginx** to traffic proxy.

2. **Create Dockerfile for Django**

Your dockerfile should:

- Use the image of Python 3.9 or newer.
- Set all the necessary dependencies on **requirements.txt**.
- Run a Django server in a container.

3. **Create docker-compose.yml**

In **docker-compose.yml**, describe all three services:

- **web** is a Django application.
- **db** - PostgreSQL to save data.
- **nginx** is a web server for processing requests.

4. **Set up Nginx**

Create a **nginx.conf** file in a **nginx** folder with the following content:

```
server {
    listen 80;

    location /static/ {
        root /var/www;
    }

    location / {
        proxy_pass http://web:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
```

5. **Test the project locally**

Start the project with the command:

```bash
docker-compose up -d
```

Make sure:

- Web project is available at http://localhost.
- connection to the PostgreSQL database works.

6. **Upload the project on GitHub**

- Create a new `lesson-4` branch in your repository.
- Download all the files of your project to the repository.
- Use the following commands to download changes:

```bash
git checkout -b lesson-4
git add .
git commit -m "Add Dockerized Django project with PostgreSQL and Nginx"
git push origin lesson-4
```

#### Acceptance criteria

1. Created the Django+Postgresql+nginx project in Docker.
2. All services are described in `docker-compose.yml`.
3. Dockerfile for Django is configured according to the requirements above.
4. Nginx works as a web server to proximate requests.
5. The project is successfully launched locally by the `docker compose up -d` command.
6. The project code is downloaded to the GitHub repository in the `lesson-4` branch.
