#!/bin/bash
i=0
IP_ADDR="localhost"
if [ $1 ]; then $IP_ADDR=$1; fi
curl "http://$IP_ADDR/"
curl "http://$IP_ADDR/init"
for i in {1..100};
    do curl "http://$IP_ADDR/add?note=note${i}";
    echo ""
done

curl http://localhost/list
