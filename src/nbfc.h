#ifndef NBFC_H_
#define NBFC_H_

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NBFC_MAX_FANS 256

struct NBFC_Error {
  int code;           // errno; 0 for protocol-level errors
  char message[256];
};

struct NBFC_FanInfo {
  const char* name;
  double temperature;
  double critical_temperature;
  bool auto_mode;
  bool critical;
  double current_speed;
  double target_speed;
  double requested_speed;
  int speed_steps;
};

struct NBFC_ServiceInfo {
  // Raw daemon response; name and selected_config_id point into this buffer.
  char* buffer;
  int pid;
  const char* selected_config_id;
  bool read_only;
  int fan_count;
  struct NBFC_FanInfo fans[NBFC_MAX_FANS];
};

// Not thread-safe: serialize concurrent callers externally.

// fan: 0-based; speed: 0-100; -1 selects auto mode; error may be NULL
int NBFC_SetFanSpeed(int fan, float speed, struct NBFC_Error* error);

// info must not be NULL; on success name/selected_config_id point into
// info->buffer, which stays valid until NBFC_FreeServiceStatus().
int NBFC_GetServiceStatus(struct NBFC_ServiceInfo* info, struct NBFC_Error* error);
void NBFC_FreeServiceStatus(struct NBFC_ServiceInfo* info);

#ifdef __cplusplus
}
#endif

#endif