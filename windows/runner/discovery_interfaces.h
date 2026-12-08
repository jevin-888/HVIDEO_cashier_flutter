#ifndef RUNNER_DISCOVERY_INTERFACES_H_
#define RUNNER_DISCOVERY_INTERFACES_H_

#include <flutter/encodable_value.h>

// Read actual IPv4 prefixes without starting PowerShell or scanning addresses.
flutter::EncodableList GetDiscoveryInterfaces();

#endif
