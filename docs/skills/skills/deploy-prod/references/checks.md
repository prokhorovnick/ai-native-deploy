# Проверки пода после выкатки

Нужно `root:true host:0 priv:false`, у каждого контейнера есть requests и limits:

```
as-role ops kubectl -n <продукт>-prod get pods -o json | jq -c '.items[]|{n:.metadata.name, root:([.spec.containers[].securityContext.runAsNonRoot]|all), host:([.spec.volumes[]?|select(.hostPath)]|length), priv:([.spec.containers[].securityContext.privileged]|any), res:([.spec.containers[]|(.resources.requests != null and .resources.limits != null)]|all)}'
```

Аннотации скрейпа (без них `/metrics` не собирается):

```
as-role ops kubectl -n <продукт>-prod get pods -o json | jq -c '.items[]|{n:.metadata.name, scrape:.metadata.annotations["prometheus.io/scrape"], port:.metadata.annotations["prometheus.io/port"], path:.metadata.annotations["prometheus.io/path"]}'
```
