# 포트폴리오 사이트 이미지.
#
# 빌드와 실행을 분리합니다. 최종 이미지에는 Maven 과 소스가 들어가지 않아서
# 작고, 메모리가 넉넉지 않은 무료 VM 에서도 가볍게 돕니다.
#
# amd64 와 arm64 모두에서 빌드됩니다. Oracle Cloud 무료 등급은 ARM 입니다.

FROM maven:3.9-eclipse-temurin-11 AS build
WORKDIR /build

COPY pom.xml ./
COPY src ./src

# 테스트는 개발 환경에서 돌립니다. 여기서 또 돌리면 배포가 느려지고,
# 테스트용 H2 까지 받아야 해서 작은 VM 에서 빌드가 버겁습니다.
RUN mvn -B clean package -DskipTests


FROM eclipse-temurin:11-jre-jammy

# root 로 돌릴 이유가 없습니다. 업로드 폴더만 쓰면 됩니다.
RUN useradd --system --create-home --uid 10001 portfolio \
    && mkdir -p /opt/portfolio/uploads \
    && chown -R portfolio:portfolio /opt/portfolio

WORKDIR /opt/portfolio
USER portfolio

# target 에는 실행 가능한 JAR 하나만 남습니다 (*.jar.original 은 걸리지 않습니다)
COPY --from=build --chown=portfolio:portfolio /build/target/*.jar app.jar

EXPOSE 8080

# 컨테이너에 할당된 메모리를 기준으로 힙을 잡습니다.
# 고정값(-Xmx512m)으로 두면 VM 을 키워도 그대로라 쓸모가 없습니다.
ENV JAVA_OPTS="-XX:MaxRAMPercentage=70 -Dfile.encoding=UTF-8"

# exec 를 붙여야 java 가 PID 1 이 되어 docker stop 의 종료 신호를 받습니다.
# (graceful shutdown 설정이 동작하려면 필요합니다)
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
