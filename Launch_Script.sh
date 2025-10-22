#!/bin/bash

# --- Script de Lanzamiento (Launch Script) para WireGuard ---
# Se ejecuta como root automáticamente.

# 1. Esperar un momento para que la red esté 100% lista
sleep 20

# 2. Instalar paquetes
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y wireguard qrencode

# 3. Configurar IP Forwarding (reenvío)
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-wireguard.conf
sysctl -p /etc/sysctl.d/99-wireguard.conf

# 4. Variables de red (Usamos las conocidas de tu instancia)
SERVER_IP="54.166.30.244"
SERVER_IFACE="ens5" # Interfaz de red de AWS

# 5. Generar claves
cd /etc/wireguard/
umask 077 # Permisos estrictos

SERVER_PRIV=$(wg genkey)
SERVER_PUB=$(echo $SERVER_PRIV | wg pubkey)
CLIENT_PRIV=$(wg genkey)
CLIENT_PUB=$(echo $CLIENT_PRIV | wg pubkey)

# 6. Crear la configuración del SERVIDOR (wg0.conf)
tee /etc/wireguard/wg0.conf > /dev/null <<EOF
[Interface]
PrivateKey = $SERVER_PRIV
Address = 10.0.0.1/24
ListenPort = 51820

# --- REGLAS DE FIREWALL (CON PARCHE MTU) ---
PostUp = iptables -I FORWARD 1 -m state --state RELATED,ESTABLISHED -j ACCEPT
PostUp = iptables -I FORWARD 2 -i %i -j ACCEPT
PostUp = iptables -t nat -A POSTROUTING -o $SERVER_IFACE -j MASQUERADE
PostUp = iptables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -i %i -j TCPMSS --set-mss 1400
    
PostDown = iptables -D FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
PostDown = iptables -D FORWARD -i %i -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -o $SERVER_IFACE -j MASQUERADE
PostDown = iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -i %i -j TCPMSS --set-mss 1400

[Peer]
# Cliente 1
PublicKey = $CLIENT_PUB
AllowedIPs = 10.0.0.2/32
EOF

# 7. Iniciar el servidor VPN
wg-quick up wg0
systemctl enable wg-quick@wg0

# 8. Crear archivo de configuración del CLIENTE en el home del usuario 'admin'
# El usuario por defecto en Debian de Lightsail es 'admin'
CLIENT_CONFIG_FILE="/home/admin/CLIENTE_VPN.conf"
tee $CLIENT_CONFIG_FILE > /dev/null <<EOF
[Interface]
# --- CLIENTE 1 ---
PrivateKey = $CLIENT_PRIV
Address = 10.0.0.2/32
DNS = 1.1.1.1, 8.8.8.8

[Peer]
# Servidor (54.166.30.244)
PublicKey = $SERVER_PUB
AllowedIPs = 0.0.0.0/0
Endpoint = $SERVER_IP:51820
PersistentKeepalive = 25
EOF

# 9. Generar QR y cambiar propietario de los archivos
qrencode -t png -o /home/admin/CLIENTE_VPN.png < $CLIENT_CONFIG_FILE
chown admin:admin /home/admin/CLIENTE_VPN.conf
chown admin:admin /home/admin/CLIENTE_VPN.png
