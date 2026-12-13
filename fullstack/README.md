server
```bash
koka -O2 --ccopts="-I. -I/nix/store/x3yrj48d2rgk2kgvnicaqvw4ygirh6l3-msgpack-c-7.0.2/include" --cclinkopts="-L/nix/store/x3yrj48d2rgk2kgvnicaqvw4ygirh6l3-msgpack-c-7.0.2/lib -lmsgpack-c" -imsgpack -e server.kk
```

client
```bash
watchexec -e kk -- koka -ivdom -e client.kk --target jsweb --outputdir dist -r -imsgpack
http-server dist -P http://127.0.0.1:8000
```
