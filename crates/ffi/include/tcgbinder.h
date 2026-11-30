// TCG Binder's API for the iPhone app: open the collection, answer API requests (the
// same JSON API the desktop and web apps use, see docs/web-api.md), close it.
// Every call blocks on files and the network: never call them on the main thread.
// Built from crates/ffi (Rust).

#ifndef TCGBINDER_H
#define TCGBINDER_H

#include <stddef.h>
#include <stdint.h>

/// An open TCG Binder: its settings, data folder and games.
typedef struct TCGBCore TCGBCore;

/// One API answer. Free it with tcgb_response_free.
typedef struct {
  int32_t status;
  uint8_t *body;
  size_t body_len;
  /// The Content-Type header, or NULL.
  char *content_type;
} TCGBResponse;

/// Opens TCG Binder with its local folder (settings, log, caches; the data folder
/// unless Settings chose another) and the folder exports are saved to. NULL on failure,
/// with *error set to why (free it with tcgb_string_free).
TCGBCore *tcgb_open(const char *local_dir, const char *export_dir, char **error);

/// Answers one API request: `method` ("GET", "POST"…), `path` ("/api/status",
/// "/api/games/mtg/cards?sort=name"…) and the request body (NULL and 0 for none).
TCGBResponse tcgb_request(const TCGBCore *core, const char *method, const char *path, const uint8_t *body, size_t body_len);

void tcgb_response_free(TCGBResponse response);
void tcgb_string_free(char *s);

/// Closes TCG Binder: its background price checks stop. Every change was already saved.
void tcgb_close(TCGBCore *core);

#endif
