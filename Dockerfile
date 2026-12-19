# ---------- Étape 1 : compilation ----------
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY global.json ./
COPY src/RoomBooking.Api/RoomBooking.Api.csproj src/RoomBooking.Api/
RUN dotnet restore src/RoomBooking.Api/RoomBooking.Api.csproj

COPY src/RoomBooking.Api/ src/RoomBooking.Api/
RUN dotnet publish src/RoomBooking.Api/RoomBooking.Api.csproj -c Release -o /app/publish --no-restore

# ---------- Étape 2 : image finale, légère et non-root ----------
FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app/publish .

ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080

# Ne pas tourner en administrateur dans le conteneur
USER $APP_UID

ENTRYPOINT ["dotnet", "RoomBooking.Api.dll"]