# PostgreSQL on Kubernetes (K3s)

A small project that runs PostgreSQL with pgvector on a single-machine Kubernetes
cluster, then deletes the database pod to show that the data survives.

> [!IMPORTANT]
> **Result:** I deleted the running database on purpose. Kubernetes had it answering
> queries again in **3.4 seconds**, with its data intact.

## What it uses

- K3s, a lightweight Kubernetes
- A StatefulSet with persistent storage
- A Secret for the password
- A readiness check, so Kubernetes knows when the database is ready

## Set up

Install K3s:

```bash
curl -sfL https://get.k3s.io | sh -s - --disable traefik
sudo k3s kubectl get nodes
```

Create the password. Use your own, and do not commit it:

```bash
sudo k3s kubectl create secret generic pg-secret --from-literal=POSTGRES_PASSWORD='pick-a-password'
```

Start PostgreSQL and wait for it:

```bash
sudo k3s kubectl apply -f postgres.yaml
sudo k3s kubectl rollout status statefulset/postgres --timeout=300s
```

## Test recovery

Run the whole test and record the results below:

```bash
bash test-recovery.sh
```

Or do it by hand.

Add some data:

```bash
sudo k3s kubectl exec postgres-0 -- psql -U postgres -c "CREATE TABLE test AS SELECT 'still here' AS note;"
```

Delete the pod and time how long it takes to come back:

```bash
time ( sudo k3s kubectl delete pod postgres-0 && sudo k3s kubectl rollout status statefulset/postgres --timeout=300s )
```

Check the data:

```bash
sudo k3s kubectl exec postgres-0 -- psql -U postgres -c "SELECT * FROM test;"
```

## My results

- Machine: MacBookPro16,2, Intel(R) Core(TM) i5-1038NG7 CPU @ 2.00GHz, 15Gi memory, Linux Mint 22.3
- Versions: k3s v1.37.4+k3s1, PostgreSQL 17.12 (Debian 17.12-1.pgdg13+1)
- Recovery time: 3.4 seconds from deleting the pod to the database answering a query
- Data survived: yes
- Pod IP address: changed from 10.42.0.13 to 10.42.0.14, so apps should connect to the Service name, not an IP address
- Tested on: 2026-12-23
- What I learned: Auto-recovery from a database being down is simplified with Kubernetes, compared with
  messing with the various Linux system files. This is great for patching, reboots and, most of all,
  recovering from unexpected downtime.

## Patching with little or no downtime

> [!TIP]
> **One rule covers PostgreSQL, MongoDB and MySQL:** patch the copies first, switch
> over, then patch the old primary.

| Database | Patch first | Switch over | Patch last |
|---|---|---|---|
| PostgreSQL | Standbys, one at a time | Promote a standby | The old primary |
| MongoDB | Secondaries, one at a time | `rs.stepDown()`, then the replica set elects a new primary | The old primary |
| MySQL | Replicas, one at a time | Promote a replica and point the apps to it | The old primary |

This is for minor updates. A PostgreSQL major version needs `pg_upgrade`, a dump and
restore, or logical replication.

On Kubernetes, the same idea applies to the machines: drain one, patch it, bring it
back, then move to the next. An operator can handle the database switchover.

This project runs one copy of PostgreSQL, so a patch or reboot means a short outage.
I did not run MongoDB or MySQL here. The table shows how the same approach carries over.

## Limits

This is one database copy on one machine. It recovers from a failed pod, not from a
failed computer. The next step is a three-copy cluster with automatic failover.

## Remove everything

This deletes K3s and the test data:

```bash
/usr/local/bin/k3s-uninstall.sh
```
