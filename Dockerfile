FROM ghcr.io/osgeo/gdal:ubuntu-small-3.13.3 AS base-all
LABEL org.opencontainers.image.authors="Camptocamp <info@camptocamp.com>"
SHELL ["/bin/bash", "-o", "pipefail", "-cux"]

RUN --mount=type=cache,target=/var/lib/apt/lists \
    --mount=type=cache,target=/var/cache,sharing=locked \
    apt-get update \
    && apt-get upgrade --assume-yes \
    && DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends python3-pip adduser curl

FROM base-all AS builder
LABEL maintainer="info@camptocamp.com"

SHELL ["/bin/bash", "-o", "pipefail", "-cux"]

COPY .nvmrc /tmp
RUN --mount=type=cache,target=/var/lib/apt/lists,id=apt-list \
    --mount=type=cache,target=/var/cache,id=var-cache,sharing=locked \
    apt-get update \
    && apt-get install --assume-yes --no-install-recommends apt-utils gpg \
    && NODE_MAJOR="$(cat /tmp/.nvmrc)" \
    && echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" > /etc/apt/sources.list.d/nodesource.list \
    && curl --silent https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor --output=/etc/apt/keyrings/nodesource.gpg \
    && apt-get update \
    && echo 'Install packages from https://github.com/qgis/QGIS/blob/<branch>/INSTALL.md \
        Remove already in GDAL image: proj, GDAL ->: \
            gdal-bin python3-gdal libgdal-dev libproj-dev \
        Remove error with SIP v6: sip-tools python3-pyqtbuild' \
    && DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
        bison build-essential ca-certificates ccache cmake cmake-curses-gui dh-python expect flex \
        flip git graphviz grass-dev libcups2-dev libdraco-dev libexiv2-dev \
        libexpat1-dev libfcgi-dev libgeographiclib-dev libgeos-dev libgsl-dev libmeshoptimizer-dev \
        libpq-dev libprotobuf-dev libqca-qt6-dev libqca-qt6-plugins libqscintilla2-qt6-dev libsfcgal-dev \
        libspatialite-dev libsqlite3-dev libsqlite3-mod-spatialite libyaml-tiny-perl \
        libzip-dev libzstd-dev lighttpd locales ninja-build nlohmann-json3-dev ocl-icd-opencl-dev opencl-headers pandoc \
        pkgconf poppler-utils protobuf-compiler pyqt6-dev pyqt6-dev-tools pyqt6.qsci-dev python3-all-dev \
        python3-autopep8 python3-dev python3-matplotlib python3-mock python3-nose2 \
        python3-owslib python3-packaging python3-psycopg2 python3-pyqt6 python3-pyqt6.qsci \
        python3-pyqt6.qtmultimedia python3-pyqt6.qtpositioning python3-pyqt6.qtserialport \
        python3-pyqt6.qtsvg python3-pyqt6.sip python3-pyqtbuild python3-termcolor python3-yaml \
        qt6-3d-assimpsceneimport-plugin qt6-3d-defaultgeometryloader-plugin qt6-3d-dev \
        qt6-3d-gltfsceneio-plugin qt6-3d-scene2d-plugin qt6-5compat-dev qt6-base-dev qt6-base-private-dev \
        qt6-multimedia-dev qt6-positioning-dev qt6-serialport-dev qt6-svg-dev qt6-tools-dev \
        qt6-tools-dev-tools qt6-webengine-dev qtkeychain-qt6-dev sip-tools \
        spawn-fcgi xauth xfonts-100dpi xfonts-75dpi xfonts-base xfonts-scalable xvfb \
    && echo 'Install some more packages' \
    && DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
        gnupg gcc clang "nodejs=${NODE_MAJOR}.*"

WORKDIR /usr/lib/
COPY package.json package-lock.json ./
RUN npm install
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/lib/node_modules/.bin

WORKDIR /tmp/

ARG QGIS_BRANCH

RUN git clone https://github.com/sbrunner/QGIS --branch=${QGIS_BRANCH} --depth=100 /src

COPY checkout_release /tmp
WORKDIR /src/
RUN /tmp/checkout_release ${QGIS_BRANCH}

ENV \
    CXX=/usr/lib/ccache/g++ \
    CC=/usr/lib/ccache/gcc \
    QT_SELECT=5

WORKDIR /src/build

RUN cmake .. \
    -GNinja \
    -DCMAKE_C_FLAGS="-O2" \
    -DCMAKE_CXX_FLAGS="-O2" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr/local \
    -DWITH_DESKTOP=OFF \
    -DWITH_SERVER=ON \
    -DWITH_SERVER_LANDINGPAGE_WEBAPP=ON \
    -DBUILD_TESTING=OFF \
    -DENABLE_TESTS=OFF \
    -DCMAKE_PREFIX_PATH=/src/external/qt3dextra-headers/cmake \
    -DWITH_3D=OFF \
    -DWITH_WAYLAND=OFF \
    -DWITH_PDAL=OFF \
    -DWITH_INTERNAL_SPATIALINDEX=ON

RUN --mount=type=cache,target=/root/.ccache,id=ccache \
    ccache --show-stats \
    && ccache --max-size=2G \
    && ninja \
    && ccache --show-stats

FROM builder AS builder-server

RUN ninja install
RUN rm -rf /usr/local/share/qgis/i18n/

FROM builder AS builder-server-debug

RUN cmake .. \
    -GNinja \
    -DCMAKE_C_FLAGS="-O2" \
    -DCMAKE_CXX_FLAGS="-O2" \
    -DCMAKE_BUILD_TYPE=DEBUG \
    -DCMAKE_INSTALL_PREFIX=/usr/local \
    -DWITH_DESKTOP=OFF \
    -DWITH_SERVER=ON \
    -DWITH_SERVER_LANDINGPAGE_WEBAPP=ON \
    -DBUILD_TESTING=OFF \
    -DENABLE_TESTS=OFF \
    -DCMAKE_PREFIX_PATH=/src/external/qt3dextra-headers/cmake \
    -DWITH_3D=OFF \
    -DWITH_WAYLAND=OFF \
    -DWITH_INTERNAL_SPATIALINDEX=ON

RUN --mount=type=cache,target=/root/.ccache,id=ccache \
    ccache --show-stats \
    && ccache --max-size=2G \
    && ninja \
    && ccache --show-stats

RUN ninja install

FROM builder AS builder-desktop

# -DWITH_3D=ON generate error: undefined reference to `Qt3DExtras::Qt3DWindow::Qt3DWindow(QScreen*)'
RUN cmake .. \
    -GNinja \
    -DCMAKE_C_FLAGS="-O2" \
    -DCMAKE_CXX_FLAGS="-O2" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr/local \
    -DWITH_DESKTOP=ON \
    -DWITH_SERVER=OFF \
    -DWITH_3D=OFF \
    -DWITH_WAYLAND=OFF \
    -DBUILD_TESTING=OFF \
    -DENABLE_TESTS=OFF \
    -DWITH_GEOREFERENCER=ON \
    -DCMAKE_PREFIX_PATH=/src/external/qt3dextra-headers/cmake \
    -DQT5_3DEXTRA_INCLUDE_DIR=/src/external/qt3dextra-headers \
    -DQT5_3DEXTRA_LIBRARY=/usr/lib/x86_64-linux-gnu/libQt53DExtras.so \
    -DQt53DExtras_DIR=/src/external/qt3dextra-headers/cmake/Qt53DExtras \
    -DWITH_INTERNAL_SPATIALINDEX=ON

RUN --mount=type=cache,target=/root/.ccache,id=ccache \
    ninja \
    && ccache --show-stats

RUN ninja install

FROM base-all AS runner
LABEL maintainer="info@camptocamp.com"

RUN --mount=type=cache,target=/var/lib/apt/lists,id=apt-list \
    --mount=type=cache,target=/var/cache,id=var-cache,sharing=locked \
    apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
        python3 python3-pip \
        python3-pyqt5 python3-pyqt5.qtsql python3-pyqt5.qsci python3-pyqt5.qtpositioning \
        python3-pyqt5.qtmultimedia python3-pyqt5.qtserialport \
        python3-pyqt6 python3-pyqt6.sip python3-pyqt6.qsci python3-pyqt6.qtpositioning \
        python3-pyqt6.qtmultimedia python3-pyqt6.qtserialport python3-pyqt6.qtsvg \
        xfonts-100dpi xfonts-75dpi xfonts-base xfonts-scalable xvfb \
        spawn-fcgi xauth apache2 libapache2-mod-fcgid binutils glibc-tools ocl-icd-libopencl1 \
        libfcgi libgslcblas0 libqca-qt5-2 libqca-qt5-2-plugins libqca-qt6-2 libzip5 \
        libqt6opengl6 libqt6sql6-sqlite libqt6concurrent6 libqt6positioning6 libqt6xml6 libqt6svg6 \
        libqt6printsupport6 libqt6webenginecore6 libqt6uitools6 \
        libqwt-qt5-6 libspatialite8t64 libsqlite3-0 libqt6keychain1 \
        libqt6serialport6 libqt6quickwidgets6 libexiv2-28 libprotobuf32t64 libprotobuf-lite32t64 \
        libgsl28 libzstd1 libdraco9 libqt6multimediawidgets6 \
    # The Ubuntu 26.04 image ships Canonical's Pebble as an untracked Go binary (not
    # patchable by apt, https://bugs.launchpad.net/cloud-images/+bug/2153133), we don't use it
    && rm -rf /usr/bin/pebble /var/lib/pebble \
    && test ! -e /usr/bin/pebble

WORKDIR /tmp

# The start-server script runs `fc-cache --really-force --system-only` when fonts
# are mounted in /etc/qgisserver/fonts, so the system font cache directories must
# be writable by the non-root user
RUN mkdir -p /var/cache/fontconfig \
    && chmod --recursive a+w /usr/share/fonts /var/cache/fontconfig

FROM runner AS runner-server

RUN --mount=type=cache,target=/var/lib/apt/lists,id=apt-list \
    --mount=type=cache,target=/var/cache,id=var-cache,sharing=locked \
    DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
        apache2 libapache2-mod-fcgid libfcgi lighttpd spawn-fcgi

# Be able to install font as nonroot
RUN chmod u+s /usr/bin/fc-cache \
    && chmod o+w /usr/local/share/fonts

# A few variables needed by Apache
ENV APACHE_CONFDIR=/etc/apache2 \
    APACHE_ENVVARS=/etc/apache2/envvars \
    APACHE_RUN_USER=www-data \
    APACHE_RUN_GROUP=www-data \
    APACHE_RUN_DIR=/tmp/apache2 \
    APACHE_PID_FILE=/tmp/apache2/apache2.pid \
    APACHE_LOCK_DIR=/var/lock/apache2 \
    APACHE_LOG_DIR=/var/log/apache2 \
    SERVER=apache \
    LIGHTTPD_CONF=/etc/lighttpd/lighttpd.conf \
    LIGHTTPD_PORT=8080 \
    LIGHTTPD_FASTCGI_HOST=spawn-fcgi \
    LIGHTTPD_FASTCGI_PORT=3000 \
    LIGHTTPD_FASTCGI_SOCKET= \
    LIGHTTPD_ACCESSLOG_FORMAT="%h %V %u %t \"%r\" %>s %b"

RUN a2enmod fcgid headers status \
    && a2dismod -f auth_basic authn_file authn_core authz_user autoindex dir \
    && rm /etc/apache2/mods-enabled/alias.conf \
    && mkdir -p ${APACHE_RUN_DIR} ${APACHE_LOCK_DIR} ${APACHE_LOG_DIR} \
    && sed -ri ' \
    s!^(\s*CustomLog)\s+\S+!\1 /proc/self/fd/1!g; \
    s!^(\s*ErrorLog)\s+\S+!\1 /proc/self/fd/2!g; \
    ' /etc/apache2/sites-enabled/000-default.conf /etc/apache2/apache2.conf \
    && sed -ri 's!LogFormat "(.*)" combined!LogFormat "%{us}T %{X-Request-Id}i \1" combined!g' /etc/apache2/apache2.conf \
    && echo 'ErrorLogFormat "%{X-Request-Id}i [%l] [pid %P] %M"' >> /etc/apache2/apache2.conf \
    && sed -i -e 's/<VirtualHost \*:80>/<VirtualHost *:8080>/' /etc/apache2/sites-available/000-default.conf \
    && sed -i -e 's/Listen 80$/Listen 8080/' /etc/apache2/ports.conf \
    && rm -rf /etc/apache2/conf-enabled/other-vhosts-access-log.conf \
    && mkdir -p /var/www/.qgis3 \
    && mkdir -p /var/www/plugins \
    && chown www-data:root /var/www/.qgis3 \
    && ln --symbolic /etc/qgisserver /project

# A few tunable variables for QGIS
ENV QGIS_SERVER_LOG_STDERR=1 \
    QGIS_CUSTOM_CONFIG_PATH=/tmp \
    QGIS_PLUGINPATH=/var/www/plugins \
    FCGID_MAX_REQUESTS_PER_PROCESS=1000 \
    FCGID_MIN_PROCESSES=1 \
    FCGID_MAX_PROCESSES=5 \
    FCGID_BUSY_TIMEOUT=300 \
    FCGID_IDLE_TIMEOUT=300 \
    FCGID_IO_TIMEOUT=40 \
    FILTER_ENV='' \
    GET_ENV=env \
    PYTHONPATH=/usr/local/share/qgis/python/:/var/www/plugins/

COPY --from=builder-server /usr/local/bin /usr/local/bin/
COPY --from=builder-server /usr/local/www/cgi-bin/ /usr/local/www/cgi-bin/
COPY --from=builder-server /usr/local/lib /usr/local/lib/
COPY --from=builder-server /usr/local/share/qgis /usr/local/share/qgis
COPY --from=builder-server /usr/local/share/qgis/resources/server/api/ogc/static/landingpage \
    /usr/local/share/qgis/resources/server/api/ogc/static/landingpage

COPY runtime /

RUN adduser www-data root \
    && chmod -R g+rw ${APACHE_CONFDIR} ${APACHE_RUN_DIR} ${APACHE_LOCK_DIR} ${APACHE_LOG_DIR} /var/lib/apache2/fcgid /var/log /var/www/.qgis3 \
    && chgrp -R root ${APACHE_LOG_DIR} /var/lib/apache2/fcgid

RUN ldconfig

VOLUME /tmp
WORKDIR /etc/qgisserver
EXPOSE 8080
CMD ["/usr/local/bin/start-server"]

# Run as the www-data user instead of root (Trivy DS-0002), the image already
# prepares the Apache paths for this user and start-server keeps port 8080
USER www-data

FROM runner-server AS runner-server-debug

# Needed again as root to install the debug tools
USER root

RUN --mount=type=cache,target=/var/lib/apt/lists,id=apt-list \
    --mount=type=cache,target=/var/cache,id=var-cache,sharing=locked \
    apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
    gdb

COPY --from=builder-server-debug /usr/local/bin /usr/local/bin/
COPY --from=builder-server-debug /usr/local/lib /usr/local/lib/
COPY --from=builder-server-debug /usr/local/share/qgis /usr/local/share/qgis

# Run as the www-data user instead of root (Trivy DS-0002)
USER www-data

FROM runner AS runner-desktop

RUN --mount=type=cache,target=/var/lib/apt/lists,id=apt-list \
    --mount=type=cache,target=/var/cache,id=var-cache,sharing=locked \
    DEBIAN_FRONTEND=noninteractive apt-get install --assume-yes --no-install-recommends \
    qt3d-assimpsceneimport-plugin qt3d-defaultgeometryloader-plugin qt3d-gltfsceneio-plugin \
    qt3d-scene2d-plugin

COPY --from=builder-desktop /usr/local/bin /usr/local/bin/
COPY --from=builder-desktop /usr/local/lib /usr/local/lib/
COPY --from=builder-desktop /usr/local/share /usr/local/share/
COPY runtime-desktop /

RUN ldconfig

WORKDIR /etc/qgisserver
CMD ["/usr/local/bin/start-client"]

FROM builder AS cache

RUN --mount=type=cache,target=/root/.ccache,id=ccache \
    ccache --show-stats \
    && cp -ar /root/.ccache /.ccache

# Run as the www-data user instead of root (Trivy DS-0002), the files are read
# with `docker cp` which does not depend on the container user
USER www-data

CMD ["tail", "-f", "/dev/null"]
