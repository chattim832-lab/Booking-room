# demo.ps1 : boucle complete en quelques commandes
$sha = git rev-parse --short=8 HEAD
Write-Host "1. Build de l'image $sha"
docker build -t room-booking-api:$sha .
Write-Host "2. Push vers le registre"
docker tag room-booking-api:$sha localhost:5000/room-booking-api:$sha
docker push localhost:5000/room-booking-api:$sha
Write-Host "3. Deploiement"
powershell -ExecutionPolicy Bypass -File deploy\deploy.ps1 -Tag $sha
Write-Host "4. Verification"
curl.exe http://127.0.0.1:8080/health
Write-Host "5. Supervision : http://localhost:3001"