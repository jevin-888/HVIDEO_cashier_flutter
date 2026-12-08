#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>

#include <cstdint>
#include <stdexcept>
#include <string>
#include <vector>

#include "discovery_interfaces.h"

flutter::EncodableList GetDiscoveryInterfaces() {
  ULONG size = 16384;
  std::vector<unsigned char> buffer(size);
  ULONG status = ERROR_BUFFER_OVERFLOW;
  for (int attempt = 0; attempt < 3 && status == ERROR_BUFFER_OVERFLOW; ++attempt) {
    buffer.resize(size);
    status = GetAdaptersAddresses(AF_INET,
        GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
        nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
  }
  flutter::EncodableList result;
  if (status == ERROR_NO_DATA) return result;
  if (status != NO_ERROR) throw std::runtime_error("Unable to read IPv4 adapters");
  auto* adapter = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data());
  for (; adapter; adapter = adapter->Next) {
    if (adapter->OperStatus != IfOperStatusUp ||
        adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;
    for (auto* item = adapter->FirstUnicastAddress; item; item = item->Next) {
      if (!item->Address.lpSockaddr || item->Address.lpSockaddr->sa_family != AF_INET ||
          item->DadState != IpDadStatePreferred) continue;
      const auto* address = reinterpret_cast<sockaddr_in*>(item->Address.lpSockaddr);
      const uint32_t ip = ntohl(address->sin_addr.s_addr);
      const auto prefix = item->OnLinkPrefixLength;
      if (ip == 0 || (ip >> 24) == 127 || (ip >> 16) == 0xa9fe ||
          (ip >> 24) >= 224 || prefix == 0 || prefix > 30) continue;
      const uint32_t mask = 0xffffffffU << (32 - prefix);
      IN_ADDR broadcast{};
      broadcast.s_addr = htonl(ip | ~mask);
      char ip_text[INET_ADDRSTRLEN]{};
      char broadcast_text[INET_ADDRSTRLEN]{};
      if (!InetNtopA(AF_INET, const_cast<IN_ADDR*>(&address->sin_addr), ip_text,
                     sizeof(ip_text)) ||
          !InetNtopA(AF_INET, &broadcast, broadcast_text, sizeof(broadcast_text))) continue;
      result.emplace_back(flutter::EncodableMap{
          {flutter::EncodableValue("address"), flutter::EncodableValue(std::string(ip_text))},
          {flutter::EncodableValue("broadcast"), flutter::EncodableValue(std::string(broadcast_text))}});
    }
  }
  return result;
}
