FROM tianon/true

COPY project /etc/qgisserver
COPY db /docker-entrypoint-initdb.d

VOLUME /etc/qgisserver
VOLUME /docker-entrypoint-initdb.d

# Run as the www-data user instead of root (Trivy DS-0002), the numeric form is
# used because the base image (tianon/true) has no user database
USER 33:33
