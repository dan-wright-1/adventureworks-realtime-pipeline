# Base image
FROM python:3.11-slim

# Set working directory
WORKDIR /app

# Optional: Set environment variables (use .env file in practice)
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

# Copy project files
COPY . /app
COPY ../requirements.txt ./
COPY utils utils/.
COPY etl etl/.
COPY main.py main.py

# Install dependencies
RUN pip install --upgrade pip
RUN pip install -r requirements.txt

# Command to run app
CMD ["python", "main.py", "--env", ".env.docker"]
