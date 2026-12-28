#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <BaseTsd.h>
typedef SSIZE_T ssize_t;
#include <enchant.h>
#include <sodium.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Line %d failed: %s\n", __LINE__, #x); exit(1); } } while(0)
#define SIGN_TEST(alg) do { \
    unsigned char pk[alg##_PUBLICKEYBYTES], sk[alg##_SECRETKEYBYTES], sig[alg##_BYTES]; \
    unsigned long long len=0; \
    CHECK(alg##_keypair(pk,sk)==0); \
    CHECK(alg##_detached(sig,&len,msg,3,sk)==0 && len==sizeof sig); \
    CHECK(alg##_verify_detached(sig,msg,3,pk)==0); \
    sig[0]^=1; CHECK(alg##_verify_detached(sig,msg,3,pk)!=0); \
    sodium_memzero(sk,sizeof sk); \
    printf("%s passed\n", #alg); \
} while(0)
static void test_sodium(void) {
    const unsigned char msg[]="abc";
    unsigned char key[crypto_secretbox_KEYBYTES],nonce[crypto_secretbox_NONCEBYTES],out[3+crypto_secretbox_MACBYTES],plain[3];
    unsigned char hash[crypto_hash_sha256_BYTES];
    char hex[65];
    CHECK(sodium_init()>=0 && !strcmp(sodium_version_string(),"1.0.23"));
    CHECK(crypto_hash_sha256(hash,msg,3)==0);
    CHECK(!strcmp(sodium_bin2hex(hex,sizeof hex,hash,sizeof hash),"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));
    printf("libsodium %s, SHA-NI %d, ARM SHA2 %d\n",sodium_version_string(),sodium_runtime_has_shani(),sodium_runtime_has_armsha2());
    crypto_secretbox_keygen(key); randombytes_buf(nonce,sizeof nonce);
    CHECK(crypto_secretbox_easy(out,msg,3,nonce,key)==0);
    CHECK(crypto_secretbox_open_easy(plain,out,sizeof out,nonce,key)==0 && memcmp(plain,msg,3)==0);
    out[0]^=1; CHECK(crypto_secretbox_open_easy(plain,out,sizeof out,nonce,key)==-1);
    SIGN_TEST(crypto_sign);
    SIGN_TEST(crypto_pqsign_mldsa44);
    SIGN_TEST(crypto_pqsign_slhdsa_sha2128s);
}
static void test_enchant(void) {
    CHECK(!strcmp(enchant_get_version(),"2.8.22"));
    for (int i=0;i<32;i++) {
        EnchantBroker *a=enchant_broker_init(), *b=enchant_broker_init();
        CHECK(a && b);
        CHECK(enchant_broker_dict_exists(a,"en_US") && enchant_broker_dict_exists(b,"en_US"));
        enchant_broker_free(b);
        EnchantDict *d=enchant_broker_request_dict(a,"en_US");
        CHECK(d && !enchant_dict_check(d,"hello",-1) && enchant_dict_check(d,"hellp",-1)>0);
        size_t n=0; char **s=enchant_dict_suggest(d,"hellp",-1,&n);
        CHECK(s && n>0);
        int found=0;
        for (size_t j=0;j<n;j++) if (!strcmp(s[j],"hello")) found=1;
        CHECK(found);
        enchant_dict_free_string_list(d,s);
        enchant_dict_add_to_session(d,"winlibstest",-1);
        CHECK(enchant_dict_check(d,"winlibstest",-1)==0);
        enchant_broker_free_dict(a,d);
        enchant_broker_free(a);
    }
    printf("Enchant %s: 32 two-broker Hunspell checks passed\n",enchant_get_version());
}
int main(void) { test_sodium(); test_enchant(); return 0; }
