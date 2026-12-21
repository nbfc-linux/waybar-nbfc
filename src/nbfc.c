#include "nbfc.h"

#include <errno.h>
#include <locale.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>

#include "nxjson.h"

#define NBFC_PROTOCOL_END_MARKER     "\nEND"
#define NBFC_PROTOCOL_BUFFER_SIZE    4096
#define NBFC_PROTOCOL_MAX_RESPONSE_SIZE (64 * 1024)
#define NBFC_SOCKET_TIMEOUT_SEC      3

static char NBFC_SocketPath[sizeof(((struct sockaddr_un *) NULL)->sun_path)];

static void NBFC_SetError(struct NBFC_Error* error, int code, const char* format, ...) {
  if (! error)
    return;

  error->code = code;

  va_list args;
  va_start(args, format);
  vsnprintf(error->message, sizeof(error->message), format, args);
  va_end(args);
}

static int NBFC_GetSocketPath(struct NBFC_Error* error) {
  if (NBFC_SocketPath[0])
    return 0;

  // The library never prints: keep the child's stderr out of the caller's.
  FILE* fh = popen("nbfc show-variable socket_file 2>/dev/null", "r");
  if (! fh) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    return -1;
  }

  fgets(NBFC_SocketPath, sizeof(NBFC_SocketPath), fh);
  NBFC_SocketPath[strcspn(NBFC_SocketPath, "\n")] = '\0';
  pclose(fh);

  if (! NBFC_SocketPath[0]) {
    NBFC_SetError(error, 0, "Cannot determine socket path");
    return -1;
  }

  return 0;
}

static bool NBFC_Send(int socket, const char* buffer, size_t length) {
  size_t total_sent = 0;

  while (total_sent < length) {
    size_t to_send = length - total_sent;

    if (to_send > NBFC_PROTOCOL_BUFFER_SIZE)
      to_send = NBFC_PROTOCOL_BUFFER_SIZE;

    ssize_t ret = send(socket, buffer + total_sent, to_send, MSG_NOSIGNAL);
    if (ret < 0) {
      // EINTR: retry; EAGAIN/EWOULDBLOCK: SO_SNDTIMEO expired, give up.
      if (errno == EINTR)
        continue;

      return false;
    }

    total_sent += (size_t) ret;
  }

  return true;
}

static int NBFC_ReceiveJson(int socket, char** buf, const nx_json** out, struct NBFC_Error* error) {
  char buffer[NBFC_PROTOCOL_BUFFER_SIZE];
  ssize_t nread;
  const nx_json* json = NULL;

  char* msg = NULL;
  size_t msg_size = 0;
  bool complete = false;

  while ((nread = read(socket, buffer, NBFC_PROTOCOL_BUFFER_SIZE)) != 0) {
    if (nread < 0) {
      if (errno == EINTR)
        continue;

      // EAGAIN: SO_RCVTIMEO expired - daemon silent, give up.
      NBFC_SetError(error, errno, "%s", strerror(errno));
      free(msg);
      return -1;
    }

    // Hard cap: a daemon that never sends the end marker must not OOM us.
    if (msg_size + (size_t) nread > NBFC_PROTOCOL_MAX_RESPONSE_SIZE) {
      NBFC_SetError(error, 0, "Response exceeds %d bytes", NBFC_PROTOCOL_MAX_RESPONSE_SIZE);
      free(msg);
      return -1;
    }

    char* new_msg = (char*) realloc(msg, msg_size + (size_t) nread + 1);

    if (! new_msg) {
      free(msg);
      NBFC_SetError(error, ENOMEM, "%s", strerror(ENOMEM));
      return -1;
    }

    msg = new_msg;
    memcpy(msg + msg_size, buffer, (size_t) nread);
    msg_size += (size_t) nread;
    msg[msg_size] = '\0';

    char *end_marker_pos = strstr(msg, NBFC_PROTOCOL_END_MARKER);
    if (end_marker_pos != NULL) {
      *end_marker_pos = '\0';
      complete = true;
      break;
    }
  }

  // EOF without end marker: response was empty or truncated.
  if (! complete) {
    NBFC_SetError(error, 0, "Received empty or incomplete response");
    free(msg);
    return -1;
  }

  // strtod/strtoll inside nxjson follow LC_NUMERIC: parse floats in the C locale.
  const char* const old_numeric = setlocale(LC_NUMERIC, "C");
  json = nx_json_parse_utf8(msg);
  setlocale(LC_NUMERIC, old_numeric);
  if (! json) {
    free(msg);
    NBFC_SetError(error, 0, "Received invalid JSON");
    return -1;
  }

  *buf = msg;
  *out = json;
  return 0;
}

static int NBFC_CreateSocket(const char* socket_path, struct NBFC_Error* error) {
  struct sockaddr_un serv_addr;

  int sock = socket(AF_UNIX, SOCK_STREAM, 0);
  if (sock < 0) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    return -1;
  }

  // Bound both directions: a silent daemon must not block the panel loop.
  struct timeval tv;
  tv.tv_sec = NBFC_SOCKET_TIMEOUT_SEC;
  tv.tv_usec = 0;
  if (setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv)) < 0 ||
      setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv)) < 0) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    close(sock);
    return -1;
  }

  memset(&serv_addr, 0, sizeof(serv_addr));
  serv_addr.sun_family = AF_UNIX;
  snprintf(serv_addr.sun_path, sizeof(serv_addr.sun_path), "%s", socket_path);

  if (connect(sock, (struct sockaddr *)&serv_addr, sizeof(serv_addr)) < 0) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    close(sock);
    return -1;
  }

  return sock;
}

static int NBFC_CheckResponse(const nx_json* response, struct NBFC_Error* error) {
  if (response->type != NX_JSON_OBJECT) {
    NBFC_SetError(error, 0, "Not a JSON object");
    return -1;
  }

  const nx_json* err = nx_json_get(response, "Error");
  if (err) {
    if (err->type == NX_JSON_STRING)
      NBFC_SetError(error, 0, "%s", err->val.text);
    else
      NBFC_SetError(error, 0, "'Error' is not a string");

    return -1;
  }

  return 0;
}

static double NBFC_Json_Number(const nx_json* json, const char* key) {
  const nx_json* value = nx_json_get(json, key);

  if (! value)
    return 0;

  if (value->type == NX_JSON_INTEGER)
    return (double) value->val.i;

  if (value->type == NX_JSON_DOUBLE)
    return value->val.dbl;

  return 0;
}

static bool NBFC_Json_Bool(const nx_json* json, const char* key) {
  const nx_json* value = nx_json_get(json, key);
  return value && value->type == NX_JSON_BOOL ? value->val.u : false;
}

static const char* NBFC_Json_String(const nx_json* json, const char* key) {
  const nx_json* value = nx_json_get(json, key);
  return value && value->type == NX_JSON_STRING ? value->val.text : NULL;
}

static void NBFC_Fan_Info_FromJson(struct NBFC_FanInfo* fan, const nx_json* json) {
  fan->name = NBFC_Json_String(json, "Name");
  fan->temperature = NBFC_Json_Number(json, "Temperature");
  fan->critical_temperature = NBFC_Json_Number(json, "CriticalTemperature");
  fan->auto_mode = NBFC_Json_Bool(json, "AutoMode");
  fan->critical = NBFC_Json_Bool(json, "Critical");
  fan->current_speed = NBFC_Json_Number(json, "CurrentSpeed");
  fan->target_speed = NBFC_Json_Number(json, "TargetSpeed");
  fan->requested_speed = NBFC_Json_Number(json, "RequestedSpeed");
  const double steps = NBFC_Json_Number(json, "SpeedSteps");
  fan->speed_steps = (int) steps;
}

int NBFC_SetFanSpeed(int fan, float speed, struct NBFC_Error* error) {
  int e = -1;
  char in[128];
  char* buf = NULL;
  const nx_json* response = NULL;

  if (error)
    memset(error, 0, sizeof(*error));

  if (NBFC_GetSocketPath(error) != 0)
    return -1;

  const int sock = NBFC_CreateSocket(NBFC_SocketPath, error);
  if (sock < 0)
    return -1;

  if (speed == -1.0f) {
    snprintf(in, sizeof(in),
      "{\"Command\":\"set-fan-speed\",\"Fan\":%d,\"Speed\":\"auto\"}\nEND",
      fan);
  }
  else {
    // snprintf("%f") follows LC_NUMERIC: format the speed with a decimal point.
    const char* const old_numeric = setlocale(LC_NUMERIC, "C");
    snprintf(in, sizeof(in),
      "{\"Command\":\"set-fan-speed\",\"Fan\":%d,\"Speed\":%f}\nEND",
      fan, (double) speed);
    setlocale(LC_NUMERIC, old_numeric);
  }

  if (! NBFC_Send(sock, in, strlen(in))) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    goto end;
  }

  if (NBFC_ReceiveJson(sock, &buf, &response, error) != 0)
    goto end;

  if (NBFC_CheckResponse(response, error) != 0)
    goto end;

  e = 0;

end:
  close(sock);
  free(buf);
  nx_json_free(response);
  return e;
}

int NBFC_GetServiceStatus(struct NBFC_ServiceInfo* info, struct NBFC_Error* error) {
  int e = -1;
  char* buf = NULL;
  const nx_json* response = NULL;
  const nx_json* fans = NULL;
  int fan_count = 0;
  double pid;

  memset(info, 0, sizeof(*info));

  if (error)
    memset(error, 0, sizeof(*error));

  if (NBFC_GetSocketPath(error) != 0)
    return -1;

  const int sock = NBFC_CreateSocket(NBFC_SocketPath, error);
  if (sock < 0)
    return -1;

  const char* const in = "{\"Command\":\"status\"}\nEND";

  if (! NBFC_Send(sock, in, strlen(in))) {
    NBFC_SetError(error, errno, "%s", strerror(errno));
    goto end;
  }

  if (NBFC_ReceiveJson(sock, &buf, &response, error) != 0)
    goto end;

  if (NBFC_CheckResponse(response, error) != 0)
    goto end;

  info->buffer = buf;
  pid = NBFC_Json_Number(response, "PID");
  info->pid = (int) pid;
  info->selected_config_id = NBFC_Json_String(response, "SelectedConfigId");
  info->read_only = NBFC_Json_Bool(response, "ReadOnly");

  fans = nx_json_get(response, "Fans");
  if (fans && fans->type == NX_JSON_ARRAY) {
    for (const nx_json* fan_json = fans->val.children.first;
         fan_json;
         fan_json = fan_json->next) {
      if (fan_count >= NBFC_MAX_FANS)
        break;

      // nx_json_get() walks val.children without a type check: skip entries
      // that are not objects, or a malformed daemon reply reads garbage.
      if (fan_json->type != NX_JSON_OBJECT)
        continue;

      NBFC_Fan_Info_FromJson(&info->fans[fan_count], fan_json);
      ++fan_count;
    }

    info->fan_count = fan_count;
  }

  e = 0;

end:
  close(sock);
  nx_json_free(response);
  if (e != 0)
    free(buf);
  return e;
}

void NBFC_FreeServiceStatus(struct NBFC_ServiceInfo* info) {
  free(info->buffer);
  memset(info, 0, sizeof(*info));
}