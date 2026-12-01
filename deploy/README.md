# 배포

Oracle Cloud 의 평생 무료 VM 한 대에 올리고, 앞에 Cloudflare 를 둡니다.

```
방문자 → Cloudflare (DNS · HTTPS · 캐시) → VM : Caddy → 앱 → MariaDB
```

VM 안에서는 컨테이너 세 개가 돕니다. 밖으로 열리는 포트는 80, 443 뿐이고
데이터베이스는 내부 네트워크에서만 보입니다.

---

## 비용

| 항목 | 비용 |
| --- | --- |
| Oracle Cloud VM | 무료 (Always Free) |
| Cloudflare DNS · HTTPS · CDN | 무료 |
| Let's Encrypt 인증서 | 무료 |
| **도메인** | **연 1~2만원** |

무료가 아닌 건 도메인 하나뿐입니다. Cloudflare 가 프록시를 하려면 도메인이
있어야 해서 이건 피할 수 없습니다. Cloudflare 에서 바로 등록하거나, 다른
곳에서 사서 네임서버만 Cloudflare 로 바꿔도 됩니다.

---

## 1. VM 만들기

[Oracle Cloud](https://cloud.oracle.com) 가입 후 **Compute → Instances → Create**.

| 항목 | 값 |
| --- | --- |
| 이미지 | Ubuntu 24.04 (또는 22.04) |
| Shape | **VM.Standard.A1.Flex** · OCPU 2 · 메모리 12GB |
| 네트워킹 | 공인 IPv4 주소 할당 **체크** |
| SSH 키 | 공개키 업로드 (없으면 `ssh-keygen -t ed25519`) |

A1 은 ARM 입니다. 이 저장소의 Dockerfile 은 ARM 에서도 빌드됩니다.

> **"Out of host capacity" 가 뜨면**
> ARM 무료 등급은 인기가 많아 지역에 따라 자리가 없습니다. 다른 가용성
> 도메인(AD-1/2/3)을 골라 보거나, 시간을 두고 다시 시도하세요.
> 급하면 `VM.Standard.E2.1.Micro` (AMD, 1GB) 두 대도 무료지만 1GB 로는
> 빌드가 빠듯합니다. `bootstrap.sh` 가 그 경우 스왑을 만들어 줍니다.

> Oracle 의 ARM 무료 한도는 2026년에 4코어/24GB → **2코어/12GB** 로
> 줄었습니다. 이 앱에는 여전히 넉넉합니다.

인스턴스가 뜨면 공인 IP 를 적어 둡니다.

---

## 2. 접속

```bash
ssh -i ~/.ssh/내키 ubuntu@<공인IP>
```

---

## 3. 포트 열기 (Oracle 콘솔)

**이 단계를 빼먹으면 뒤가 전부 막힙니다.** Oracle 은 기본적으로 22번만 엽니다.

Instance → Primary VNIC → Subnet → **Security List** → *Add Ingress Rules*

| Source CIDR | Protocol | Destination Port |
| --- | --- | --- |
| 0.0.0.0/0 | TCP | 80 |
| 0.0.0.0/0 | TCP | 443 |

VM 안쪽 iptables 는 다음 단계에서 자동으로 엽니다.

---

## 4. 서버 준비

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/ryu9634/profile_display.git
cd profile_display/deploy
bash bootstrap.sh
```

Docker 설치, 방화벽, (필요시) 스왑까지 해 줍니다. 끝나면 한 번 로그아웃했다
다시 접속하세요 — `docker` 를 `sudo` 없이 쓰기 위해서입니다.

> 저장소가 비공개라면 `git clone` 에 토큰이 필요합니다.
> `https://<토큰>@github.com/ryu9634/profile_display.git`

---

## 5. 설정 파일

```bash
cd ~/profile_display/deploy
cp .env.example .env
openssl rand -base64 24   # 비밀번호 만들 때 쓰세요
nano .env
```

`SITE_DOMAIN` 과 비밀번호 네 개를 채웁니다. `.env` 는 깃에 올라가지 않습니다.

---

## 6. DNS 연결 (Cloudflare)

Cloudflare 대시보드 → 도메인 선택 → **DNS**

| Type | Name | Content | Proxy |
| --- | --- | --- | --- |
| A | `@` | VM 공인 IP | **DNS only (회색 구름)** |
| A | `www` | VM 공인 IP | **DNS only (회색 구름)** |

**지금은 회색 구름입니다.** 주황색으로 켜 두면 Let's Encrypt 인증서 발급이
실패할 수 있습니다. 인증서를 받은 뒤 8단계에서 켭니다.

`dig +short 내도메인` 이 VM 의 IP 를 돌려줄 때까지 기다립니다 (보통 1분 안).

---

## 7. 띄우기

```bash
docker compose up -d --build
```

ARM VM 에서 첫 빌드는 3~5분쯤 걸립니다. 진행 상황은:

```bash
docker compose logs -f
```

`Started PortfolioApplication` 과 Caddy 의 `certificate obtained successfully`
가 보이면 성공입니다. 브라우저에서 `https://내도메인` 으로 확인하세요.

잘 안 되면 → 아래 "막혔을 때".

---

## 8. Cloudflare 켜기

인증서가 발급된 걸 확인한 뒤:

1. **SSL/TLS → Overview → `Full (strict)`** 로 변경
   (`Flexible` 로 두면 무한 리다이렉트가 납니다)
2. **DNS** 에서 두 A 레코드를 **주황색 구름**으로 전환
3. **SSL/TLS → Edge Certificates → Always Use HTTPS** 켜기

이제 Cloudflare 가 캐시와 DDoS 방어를 맡고, 원본 서버 IP 가 가려집니다.

---

## 9. 첫 로그인

`https://내도메인/admin` 에서 `.env` 의 `ADMIN_USERNAME` / `ADMIN_PASSWORD`
로 로그인한 뒤, **계정 · 비밀번호** 메뉴에서 바로 바꾸세요.
바꾸고 나면 `.env` 의 값은 더 이상 쓰이지 않습니다.

---

## 운영

**코드 업데이트**

```bash
cd ~/profile_display && git pull
cd deploy && docker compose up -d --build
```

**백업** — 작품 이미지는 다시 만들 수 없습니다. 꼭 돌리세요.

```bash
bash backup.sh
```

매일 자동으로:

```bash
crontab -e
# 17 4 * * * cd /home/ubuntu/profile_display/deploy && bash backup.sh >> backup.log 2>&1
```

받은 백업은 VM 바깥으로 옮겨 두세요. VM 이 사라지면 백업도 같이 사라집니다.

```bash
scp -r ubuntu@<공인IP>:~/profile_display/deploy/backups ./
```

**로그**

```bash
docker compose logs -f app      # 앱
docker compose logs -f caddy    # 인증서 · 접속
```

**관리자 비밀번호를 잊었을 때**

```bash
# .env 에서 ADMIN_PASSWORD 를 새로 적고 ADMIN_RESET_PASSWORD=true
docker compose up -d
# 로그인 되는 걸 확인한 뒤 반드시 false 로 되돌리고
docker compose up -d
```

---

## 막혔을 때

**브라우저에서 아예 연결이 안 된다**

```bash
curl -I http://localhost          # VM 안에서 — 여기서 응답이 오면 앱은 정상
```

응답이 오는데 밖에서 안 되면 네트워크 문제입니다. 3단계(Oracle 보안 목록)와
`sudo iptables -L INPUT -n --line-numbers` 를 확인하세요.

**인증서 발급이 실패한다**

```bash
docker compose logs caddy | grep -i -A5 "obtain certificate"
```

흔한 원인: DNS 가 아직 안 퍼졌다 / 6단계에서 주황색 구름을 켜 뒀다 /
80 번 포트가 막혀 있다.

**무한 리다이렉트가 난다**

Cloudflare SSL/TLS 모드가 `Flexible` 입니다. `Full (strict)` 로 바꾸세요.

**로그인이 유지되지 않는다**

운영 프로파일은 세션 쿠키에 `Secure` 를 붙입니다. `https://` 로 접속하고
있는지 확인하세요. IP 로 직접 접속하면 로그인 상태가 유지되지 않습니다.

**앱이 DB 를 못 찾는다**

```bash
docker compose ps        # db 가 healthy 인지
docker compose logs db
```

**빌드가 중간에 죽는다 (메모리)**

1GB 인스턴스라면 스왑이 있는지 보세요: `free -h`.
없으면 `bash bootstrap.sh` 를 다시 실행하면 만들어 줍니다.

---

## 알아 둘 것

- Oracle 은 **오래 놀고 있는 무료 인스턴스를 회수할 수 있습니다.** 7일간
  CPU·네트워크·메모리 사용률이 기준 아래면 대상이 됩니다. 백업이 중요한
  이유입니다.
- 무료 등급 블록 스토리지는 전체 200GB 까지입니다.
- Cloudflare 무료 플랜은 업로드 요청 본문을 100MB 로 제한합니다.
  이 앱은 10MB 제한이라 문제되지 않습니다.
- 원본 IP 가 알려지면 Cloudflare 를 우회해 직접 접속할 수 있습니다.
  더 조이려면 Oracle 보안 목록의 80/443 소스를
  [Cloudflare IP 대역](https://www.cloudflare.com/ips/)으로 제한하세요.
