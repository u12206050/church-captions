// Sharing the captions: a link to the online relay, and a small web server for the church Wi-Fi.
// Nothing here waits for the network, so the window's own thread can call it.
#pragma once
#include <stddef.h>
#include <stdint.h>

// ---- to the relay (share_mac.m, share_win.c) ----
enum { CC_LINK_OFF = 0, CC_LINK_CONNECTING = 1, CC_LINK_OPEN = 2, CC_LINK_LOST = 3, CC_LINK_REPLACED = 4, CC_LINK_REFUSED = 5 };
void    cc_link_open(const uint8_t *url, size_t url_len, const uint8_t *key, size_t key_len); // wss://…; drops the one before
int32_t cc_link_state(void);
int32_t cc_link_send(const uint8_t *text, size_t len);   // 0 = taken
int64_t cc_link_next(uint8_t *out, size_t cap);          // the next message's length, -1 = none
void    cc_link_close(int32_t wait_ms);                  // after what was sent has gone out, or `wait_ms`
void    cc_stay_awake(int32_t on);                       // keeps the computer from sleeping

// ---- on the church Wi-Fi (share_local.c) ----
// Serves `page` at /CODE and the captions at /CODE/live. Returns the port, or -1.
int32_t cc_local_start(const uint8_t *code, size_t code_len, const uint8_t *page, size_t page_len);
void    cc_local_tell(const uint8_t *change, size_t change_len, const uint8_t *whole, size_t whole_len);
int32_t cc_local_viewers(int32_t tunnel);                // 1 = those who came through the tunnel, 0 = the others
int32_t cc_local_inner(void);                            // the port of the tunnel's own way in, which only this computer can reach
void    cc_local_stop(void);
size_t  cc_local_address(uint8_t *out, size_t cap);      // "192.168.1.20", 0 = not on a network

// ---- from the internet without a relay: Cloudflare's own program, cloudflared (share_mac.m, share_win.c) ----
// It opens a "quick tunnel" to a port on this computer. It never outlives the app, also not when the app crashes.
size_t  cc_tunnel_tool(uint8_t *out, size_t cap);        // where cloudflared is, 0 = not on this computer
int32_t cc_tunnel_start(const uint8_t *tool, size_t tool_len, int32_t port); // 0 = started; ends the one before
int64_t cc_tunnel_read(uint8_t *out, size_t cap);        // what it says, as ASCII; -1 = nothing new, -2 = it has ended
void    cc_tunnel_stop(void);                            // a moment later, so that the last words get out
