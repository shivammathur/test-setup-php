#include <winsock2.h>
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <rrd.h>
#include <librdkafka/rdkafka.h>

int main(void) {
    rd_kafka_conf_t *conf = rd_kafka_conf_new();
    char err[256];
    if (rd_kafka_conf_set(conf, "compression.codec", "zstd", err, sizeof err) != RD_KAFKA_CONF_OK) return 1;
    rd_kafka_conf_destroy(conf);

    const char *definition[] = {"DS:v:GAUGE:120:U:U", "RRA:AVERAGE:0.5:1:50"};
    if (rrd_create_r("sdk.rrd",60,1700000000,2,definition)) return 2;
    const char *updates[] = {"1700000060:12","1700000120:16","1700000180:18"};
    if (rrd_update_r("sdk.rrd",NULL,3,updates)) return 3;
    const char *graph[] = {"graph","sdk.png","--start","1700000000","--end","1700000180",
        "DEF:value=sdk.rrd:v:AVERAGE","LINE1:value#006699:Winlibs",NULL};
    int x = 0,y = 0;
    double min,max;
    char **calcs = NULL;
    if (rrd_graph(8,graph,&calcs,&x,&y,NULL,&min,&max)) {
        fprintf(stderr,"%s\n",rrd_get_error()); return 4;
    }
    if (x<=0 || y<=0) return 5;
    FILE *file=fopen("sdk.png","rb");
    char signature[8];
    if (!file || fread(signature,1,8,file)!=8 || memcmp(signature,"\x89PNG\r\n\x1a\n",8)) return 6;
    fclose(file);

    HMODULE pango=LoadLibraryA("pango-1.0-0.dll");
    typedef void *(__cdecl *Parse)(const char *);
    typedef const char *(__cdecl *Family)(const void *);
    typedef void (__cdecl *Free)(void *);
    Parse parse=pango ? (Parse)GetProcAddress(pango,"pango_font_description_from_string") : NULL;
    Family family=pango ? (Family)GetProcAddress(pango,"pango_font_description_get_family") : NULL;
    Free release=pango ? (Free)GetProcAddress(pango,"pango_font_description_free") : NULL;
    if (!parse || !family || !release) return 7;
    void *font=parse("Arial 12");
    if (!font || strcmp(family(font),"Arial")) return 8;
    release(font);
    return 0;
}
