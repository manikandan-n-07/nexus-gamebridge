#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <ws2bth.h>
#include <windows.h>
#include <bluetoothapis.h>
#include <initguid.h>

#include <cstdio>
#include <cstring>

#include "nexus_win_native.h"

namespace {

// {7A4B9C20-6F3D-4E1A-9B80-4E5847420001}
DEFINE_GUID(NXGB_BT_SPP_SERVICE_GUID,
    0x7A4B9C20, 0x6F3D, 0x4E1A, 0x9B, 0x80, 0x4E, 0x58, 0x47, 0x42, 0x00, 0x01);

bool ensure_wsa() {
    static bool initialized = false;
    if (!initialized) {
        WSADATA wsa{};
        if (WSAStartup(MAKEWORD(2, 2), &wsa) == 0) {
            initialized = true;
        }
    }
    return initialized;
}

void utf16_to_utf8(const wchar_t* src, char* dst, size_t dst_len) {
    if (!dst || dst_len == 0) return;
    dst[0] = '\0';
    if (!src) return;
    WideCharToMultiByte(CP_UTF8, 0, src, -1, dst, static_cast<int>(dst_len) - 1, nullptr, nullptr);
    dst[dst_len - 1] = '\0';
}

struct BtListenerHandle {
    SOCKET sock = INVALID_SOCKET;
    SOCKADDR_BTH local_addr{};
    CSADDR_INFO csaddr{};
    WSAQUERYSETW query_set{};
    GUID service_guid{};
    wchar_t service_name[64]{};
    bool sdp_registered = false;
};

struct BtClientHandle {
    SOCKET sock = INVALID_SOCKET;
};

} // namespace

extern "C" {

int32_t nxgb_bt_adapter_status(NxgbBtAdapterInfo* out_info) {
    if (!out_info) return -1;
    std::memset(out_info, 0, sizeof(*out_info));

    BLUETOOTH_FIND_RADIO_PARAMS params{sizeof(BLUETOOTH_FIND_RADIO_PARAMS)};
    HANDLE radio = nullptr;
    HBLUETOOTH_RADIO_FIND find = BluetoothFindFirstRadio(&params, &radio);
    if (!find || !radio) {
        std::snprintf(out_info->name, sizeof(out_info->name), "No Bluetooth radio found");
        return 0;
    }

    BLUETOOTH_RADIO_INFO radio_info{};
    radio_info.dwSize = sizeof(BLUETOOTH_RADIO_INFO);
    if (BluetoothGetRadioInfo(radio, &radio_info) == ERROR_SUCCESS) {
        out_info->available = 1;
        out_info->address = radio_info.address.ullLong;
        utf16_to_utf8(radio_info.szName, out_info->name, sizeof(out_info->name));
    }
    CloseHandle(radio);
    BluetoothFindRadioClose(find);
    return out_info->available;
}

int32_t nxgb_bt_list_paired_devices(NxgbBtDeviceInfo* out_list, int32_t max_items) {
    if (!out_list || max_items <= 0) return 0;

    BLUETOOTH_DEVICE_SEARCH_PARAMS search{};
    search.dwSize = sizeof(BLUETOOTH_DEVICE_SEARCH_PARAMS);
    search.fReturnAuthenticated = TRUE;
    search.fReturnRemembered = TRUE;
    search.fReturnConnected = TRUE;
    search.fReturnUnknown = FALSE;
    search.fIssueInquiry = FALSE;
    search.cTimeoutMultiplier = 1;

    BLUETOOTH_DEVICE_INFO dev_info{};
    dev_info.dwSize = sizeof(BLUETOOTH_DEVICE_INFO);
    HBLUETOOTH_DEVICE_FIND find = BluetoothFindFirstDevice(&search, &dev_info);
    if (!find) return 0;

    int32_t count = 0;
    do {
        if (count >= max_items) break;
        NxgbBtDeviceInfo& item = out_list[count++];
        std::memset(&item, 0, sizeof(item));
        item.address = dev_info.Address.ullLong;
        item.connected = dev_info.fConnected ? 1 : 0;
        item.remembered = dev_info.fRemembered ? 1 : 0;
        item.authenticated = dev_info.fAuthenticated ? 1 : 0;
        utf16_to_utf8(dev_info.szName, item.name, sizeof(item.name));
        dev_info.dwSize = sizeof(BLUETOOTH_DEVICE_INFO);
    } while (BluetoothFindNextDevice(find, &dev_info));

    BluetoothFindDeviceClose(find);
    return count;
}

void* nxgb_bt_rfcomm_listen_start(const char* service_name, int32_t* out_channel) {
    if (out_channel) *out_channel = -1;
    if (!ensure_wsa()) return nullptr;

    SOCKET s = socket(AF_BTH, SOCK_STREAM, BTHPROTO_RFCOMM);
    if (s == INVALID_SOCKET) {
        return nullptr;
    }

    SOCKADDR_BTH bind_addr{};
    bind_addr.addressFamily = AF_BTH;
    bind_addr.port = BT_PORT_ANY;

    if (bind(s, reinterpret_cast<const sockaddr*>(&bind_addr), sizeof(bind_addr)) == SOCKET_ERROR) {
        closesocket(s);
        return nullptr;
    }

    auto* listener = new BtListenerHandle();
    listener->sock = s;
    int addr_len = sizeof(listener->local_addr);
    if (getsockname(s, reinterpret_cast<sockaddr*>(&listener->local_addr), &addr_len) == SOCKET_ERROR) {
        closesocket(s);
        delete listener;
        return nullptr;
    }

    if (listen(s, 2) == SOCKET_ERROR) {
        closesocket(s);
        delete listener;
        return nullptr;
    }

    if (out_channel) {
        *out_channel = static_cast<int32_t>(listener->local_addr.port);
    }

    // Register SDP record so Android BluetoothDevice.createRfcommSocketToServiceRecord(UUID) resolves it.
    MultiByteToWideChar(CP_UTF8, 0, service_name ? service_name : "NEXUS GAMEBRIDGE", -1, listener->service_name, 63);
    listener->service_guid = NXGB_BT_SPP_SERVICE_GUID;

    listener->csaddr.LocalAddr.iSockaddrLength = sizeof(SOCKADDR_BTH);
    listener->csaddr.LocalAddr.lpSockaddr = reinterpret_cast<LPSOCKADDR>(&listener->local_addr);
    listener->csaddr.RemoteAddr.iSockaddrLength = sizeof(SOCKADDR_BTH);
    listener->csaddr.RemoteAddr.lpSockaddr = reinterpret_cast<LPSOCKADDR>(&listener->local_addr);
    listener->csaddr.iSocketType = SOCK_STREAM;
    listener->csaddr.iProtocol = BTHPROTO_RFCOMM;

    listener->query_set.dwSize = sizeof(WSAQUERYSETW);
    listener->query_set.lpServiceClassId = &listener->service_guid;
    listener->query_set.lpszServiceInstanceName = listener->service_name;
    listener->query_set.dwNameSpace = NS_BTH;
    listener->query_set.dwNumberOfCsAddrs = 1;
    listener->query_set.lpcsaBuffer = &listener->csaddr;

    if (WSASetServiceW(&listener->query_set, RNRSERVICE_REGISTER, 0) == 0) {
        listener->sdp_registered = true;
    }

    return listener;
}

int32_t nxgb_bt_rfcomm_accept(
    void* listener_ptr,
    uint32_t timeout_ms,
    void** out_client_sock,
    char* peer_name,
    int32_t name_len
) {
    if (!listener_ptr || !out_client_sock) return -1;
    *out_client_sock = nullptr;
    auto* listener = static_cast<BtListenerHandle*>(listener_ptr);

    fd_set read_fds;
    FD_ZERO(&read_fds);
    FD_SET(listener->sock, &read_fds);

    timeval tv{};
    tv.tv_sec = static_cast<long>(timeout_ms / 1000);
    tv.tv_usec = static_cast<long>((timeout_ms % 1000) * 1000);

    int sel = select(0, &read_fds, nullptr, nullptr, &tv);
    if (sel <= 0) {
        return sel; // 0 = timeout, <0 = error
    }

    SOCKADDR_BTH peer_addr{};
    int peer_len = sizeof(peer_addr);
    SOCKET client = accept(listener->sock, reinterpret_cast<sockaddr*>(&peer_addr), &peer_len);
    if (client == INVALID_SOCKET) {
        return -1;
    }

    if (peer_name && name_len > 0) {
        std::snprintf(peer_name, static_cast<size_t>(name_len),
                      "BT-%012llX", static_cast<unsigned long long>(peer_addr.btAddr));
    }

    auto* handle = new BtClientHandle();
    handle->sock = client;
    *out_client_sock = handle;
    return 1;
}

int32_t nxgb_bt_rfcomm_recv(void* client_ptr, uint8_t* buf, int32_t max_len, uint32_t timeout_ms) {
    if (!client_ptr || !buf || max_len <= 0) return -1;
    auto* client = static_cast<BtClientHandle*>(client_ptr);

    fd_set read_fds;
    FD_ZERO(&read_fds);
    FD_SET(client->sock, &read_fds);

    timeval tv{};
    tv.tv_sec = static_cast<long>(timeout_ms / 1000);
    tv.tv_usec = static_cast<long>((timeout_ms % 1000) * 1000);

    int sel = select(0, &read_fds, nullptr, nullptr, &tv);
    if (sel == 0) return 0; // timeout, no bytes yet
    if (sel < 0) return -1;

    int received = recv(client->sock, reinterpret_cast<char*>(buf), max_len, 0);
    if (received <= 0) {
        return -2; // peer closed or socket error
    }
    return received;
}

int32_t nxgb_bt_rfcomm_send(void* client_ptr, const uint8_t* buf, int32_t len) {
    if (!client_ptr || !buf || len <= 0) return -1;
    auto* client = static_cast<BtClientHandle*>(client_ptr);
    int sent = send(client->sock, reinterpret_cast<const char*>(buf), len, 0);
    return (sent == len) ? sent : -1;
}

void nxgb_bt_rfcomm_close_client(void* client_ptr) {
    if (!client_ptr) return;
    auto* client = static_cast<BtClientHandle*>(client_ptr);
    if (client->sock != INVALID_SOCKET) {
        closesocket(client->sock);
    }
    delete client;
}

void nxgb_bt_rfcomm_close_listener(void* listener_ptr) {
    if (!listener_ptr) return;
    auto* listener = static_cast<BtListenerHandle*>(listener_ptr);
    if (listener->sdp_registered) {
        WSASetServiceW(&listener->query_set, RNRSERVICE_DELETE, 0);
    }
    if (listener->sock != INVALID_SOCKET) {
        closesocket(listener->sock);
    }
    delete listener;
}

} // extern "C"
