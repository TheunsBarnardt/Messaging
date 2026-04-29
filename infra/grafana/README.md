# Grafana Dashboards

Committed JSON for the dashboards we ship.

## Contents

- `dashboards/messaging-overview.json` — connections, msg/sec, p50/p95/p99
  request latency, push fan-out lag, success rate, Repo query duration,
  5xx rate, LiveKit room/participant counts.

## Provisioning

These are intended to be loaded via Grafana's [dashboard provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/#dashboards):

```yaml
# /etc/grafana/provisioning/dashboards/messaging.yml
apiVersion: 1
providers:
  - name: messaging
    folder: Messaging
    type: file
    options:
      path: /etc/grafana/dashboards
```

Then mount this directory into the Grafana container at
`/etc/grafana/dashboards`.

## Required Prometheus metrics

The dashboards expect these series, sourced from the OpenTelemetry
collector (`OTEL_EXPORTER_OTLP_ENDPOINT`) and the OpenMetrics scrape
on the LiveKit `/metrics` endpoint:

| Metric                                            | Source                                                           |
| ------------------------------------------------- | ---------------------------------------------------------------- |
| `phoenix_socket_connected`                        | Phoenix telemetry → OTel                                         |
| `messaging_messages_sent_total`                   | Custom span in `Conversations.broadcast/2` (Phase 14 wires this) |
| `http_server_duration_seconds_bucket`             | `OpentelemetryPhoenix`                                           |
| `messaging_push_dispatch_duration_seconds_bucket` | Custom span in `Push.dispatch/2` (Phase 14 wires this)           |
| `messaging_push_dispatched_total{status}`         | Custom counter                                                   |
| `ecto_query_duration_seconds_bucket`              | `OpentelemetryEcto`                                              |
| `http_server_requests_total{status}`              | `OpentelemetryPhoenix`                                           |
| `livekit_rooms` / `livekit_participants`          | LiveKit's Prometheus exporter                                    |

Phase 14 ships the dashboard JSON + the OTel scaffolding; the _custom_
counters/histograms (`messaging_messages_sent_total`,
`messaging_push_dispatch_duration_seconds`) are stubbed in the comments
of the related modules and become real once OTel deps are pulled. See
`PHASE_14_SUMMARY.md`.
