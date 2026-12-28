// The files of kit/ and what the kit has of plugins/apps, inside the program: `yobu plugin new` and `yobu plugin build` need nothing else of Yobu.
#include <stddef.h>

#define FILE_OF(name) static const char name[] = {
FILE_OF(clang)
#embed "../../kit/clang"
};
FILE_OF(image)
#embed "../../kit/image.c"
};
FILE_OF(tool_json)
#embed "../../kit/tool/plugin.json"
};
FILE_OF(tool_main)
#embed "../../kit/tool/main.blood"
};
FILE_OF(tool_tests)
#embed "../../kit/tool/main_tests.blood"
};
FILE_OF(tool_door)
#embed "../../kit/tool/door.blood"
};
FILE_OF(tool_package)
#embed "../../kit/tool/package.blood"
};
FILE_OF(look_json)
#embed "../../kit/look/plugin.json"
};
FILE_OF(look_main)
#embed "../../kit/look/main.blood"
};
FILE_OF(look_tests)
#embed "../../kit/look/main_tests.blood"
};
FILE_OF(look_door)
#embed "../../kit/look/door.blood"
};
FILE_OF(look_package)
#embed "../../kit/look/package.blood"
};
FILE_OF(apps_door)
#embed "../../plugins/apps/door.blood"
};
FILE_OF(apps_package)
#embed "../../plugins/apps/package.blood"
};
FILE_OF(threads_door)
#embed "../../plugins/t3-threads/door.blood"
};
FILE_OF(threads_package)
#embed "../../plugins/t3-threads/package.blood"
};

const char *kit_file(int i, size_t *len) {
	static const struct { const char *at; size_t len; } all[] = {
#define ONE(name) {name, sizeof name}
		ONE(clang), ONE(image), ONE(tool_json), ONE(tool_main), ONE(tool_tests), ONE(tool_door), ONE(tool_package),
		ONE(look_json), ONE(look_main), ONE(look_tests), ONE(look_door), ONE(look_package),
		ONE(apps_door), ONE(apps_package), ONE(threads_door), ONE(threads_package),
	};
	*len = all[i].len;
	return all[i].at;
}
