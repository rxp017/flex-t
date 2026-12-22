/// Shared sync constants for Flex T. LAN server and encrypted Cloudflare relay.
const String kDefaultRelayUrl =
    'https://flex-t-relay.flext.workers.dev';

const int kLanPort = 47615;
const int kLanFallbackMaxPort = 47620;
const int kMaxEnvelopeSoftBytes = 900 * 1024;
