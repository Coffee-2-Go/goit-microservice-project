# Use Python 3.12 base image
FROM python:3.12-slim

# Set working directory
WORKDIR /code/web

# Install dependencies
COPY ./requirements.txt /code/web/requirements.txt
RUN pip install --no-cache-dir --upgrade -r requirements.txt
# requirements.txt instead of /code/web/requirements.txt because the workdir is already /code/web

# Copy project files
COPY . /code/web

EXPOSE 8000

# Collect assets into the shared volume before starting Gunicorn.
CMD ["sh", "-c", "python manage.py collectstatic --noinput --clear && exec gunicorn --bind 0.0.0.0:8000 djangoapp.wsgi:application"]
