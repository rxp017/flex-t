# Flex T. Encrypted Relay (Self-Hosting)

This Cloudflare Worker + D1 database relays **end-to-end encrypted** (`AES-256-GCM`) Flex T. snapshots between your PC and phone when you are on different networks. The relay never sees your encryption key, chat titles, or token stats.

## Self-host in 4 commands

1. Install Wrangler and sign in:
   ```bash
   npx wrangler login
   ```
2. Create the D1 database:
   ```bash
   npx wrangler d1 create flex_t_relay
   ```
   Copy the printed `database_id` into `wrangler.jsonc`.
3. Initialize the schema:
   ```bash
   npx wrangler d1 execute flex_t_relay --remote --file schema.sql
   ```
4. Deploy the Worker:
   ```bash
   npx wrangler deploy
   ```
5. Paste the printed `https://flex-t-relay.<your-subdomain>.workers.dev` URL into **Flex T. -> Phone -> Advanced -> Custom Relay URL** and tap **Reset pairing** (or **Sync now**).
