# setup.ps1 - Prepare all prerequisites for the Qdrant RAG demo

$ErrorActionPreference = "Stop"

Write-Host "`n=== 1. Checking Docker ===" -ForegroundColor Cyan
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Error "Docker is not installed. Install it from https://www.docker.com/products/docker-desktop and re-run this script."
}
Write-Host "Docker found." -ForegroundColor Green

Write-Host "`n=== 2. Starting Qdrant ===" -ForegroundColor Cyan
$qdrantRunning = docker ps --filter "name=qdrant" --format "{{.Names}}" 2>$null
if ($qdrantRunning -eq "qdrant") {
    Write-Host "Qdrant container already running." -ForegroundColor Green
} else {
    docker run -d --name qdrant -p 6333:6333 -p 6334:6334 `
        -v "${PWD}/qdrant_storage:/qdrant/storage:z" `
        qdrant/qdrant
    Write-Host "Qdrant started. Dashboard: http://localhost:6333/dashboard" -ForegroundColor Green
}

Write-Host "`n=== 3. Creating Python virtual environment ===" -ForegroundColor Cyan
if (Test-Path ".\venv") {
    Write-Host "venv already exists, skipping." -ForegroundColor Yellow
} else {
    # --without-pip avoids a known hang in Python 3.12's ensurepip during venv creation
    python -m venv --without-pip .\venv
    .\venv\Scripts\python.exe -m ensurepip --upgrade
    Write-Host "venv created." -ForegroundColor Green
}

Write-Host "`n=== 4. Installing Python packages ===" -ForegroundColor Cyan
.\venv\Scripts\pip.exe install --upgrade pip
.\venv\Scripts\pip.exe install qdrant-client sentence-transformers ollama
Write-Host "Python packages installed." -ForegroundColor Green

Write-Host "`n=== 5. Installing Ollama ===" -ForegroundColor Cyan
if (Get-Command ollama -ErrorAction SilentlyContinue) {
    Write-Host "Ollama already installed." -ForegroundColor Yellow
} else {
    irm https://ollama.com/install.ps1 | iex
    Write-Host "Ollama installed." -ForegroundColor Green
}

Write-Host "`n=== 6. Pulling llama3.2:3b model (~2 GB) ===" -ForegroundColor Cyan
ollama pull llama3.2:3b
Write-Host "Model ready." -ForegroundColor Green

Write-Host "`n=== All done! Run the demo with: ===" -ForegroundColor Cyan
Write-Host "  .\venv\Scripts\python.exe .\search.py" -ForegroundColor White
