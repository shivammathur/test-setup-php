#include <stdio.h>
#include <string.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/ssl.h>
#ifdef TEST_PECL
#include <librdkafka/rdkafka.h>
#include <rabbitmq-c/amqp.h>
#include <rabbitmq-c/ssl_socket.h>
#endif

int main(int argc, char **argv) {
    static const unsigned char expected[] = {
        0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea,0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23,0xb0,
        0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c,0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad
    };
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int length = 0;
    if (argc != 2 || strcmp(OpenSSL_version(OPENSSL_VERSION_STRING), argv[1]) != 0) return 1;
    if (!EVP_Digest("abc", 3, digest, &length, EVP_sha256(), NULL) ||
        length != sizeof(expected) || memcmp(digest, expected, sizeof(expected))) return 2;
    SSL_CTX *ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx || !SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION)) return 3;
    SSL_CTX_free(ctx);
#ifdef TEST_PECL
    amqp_connection_state_t conn = amqp_new_connection();
    if (!conn || !amqp_ssl_socket_new(conn)) return 4;
    if (amqp_destroy_connection(conn) != AMQP_STATUS_OK) return 5;
    char err[512];
    rd_kafka_conf_t *conf = rd_kafka_conf_new();
    if (!conf || rd_kafka_conf_set(conf, "security.protocol", "ssl", err, sizeof(err)) != RD_KAFKA_CONF_OK) return 6;
    rd_kafka_t *producer = rd_kafka_new(RD_KAFKA_PRODUCER, conf, err, sizeof(err));
    if (!producer) { fprintf(stderr, "%s\n",err); return 7; }
    rd_kafka_destroy(producer);
#endif
    printf("Passed with %s\n", OpenSSL_version(OPENSSL_VERSION));
    return 0;
}
