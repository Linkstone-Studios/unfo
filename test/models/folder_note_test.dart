import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/folder_note.dart';

void main() {
  test('names rebuildable folders and leaves documents alone', () {
    expect(
      folderNote('/Users/a/app/node_modules', isDirectory: true),
      'Project packages. They can be downloaded again.',
    );
    expect(
      folderNote(
        r'C:\src\app\node_modules\leftpad\index.js',
        isDirectory: false,
      ),
      'Project packages. They can be downloaded again.',
    );
    expect(
      folderNote(
        '/Users/a/Library/Developer/Xcode/DerivedData/App/Build',
        isDirectory: true,
      ),
      "Xcode's build data. The next build creates it again.",
    );
    expect(
      folderNote(
        '/Users/a/Library/Developer/CoreSimulator/Devices/ABC',
        isDirectory: true,
      ),
      'iOS Simulator data. Removing it deletes that simulator. Xcode can create one again.',
    );
    expect(
      folderNote('/Users/a/Library/Caches/Homebrew', isDirectory: true),
      'A cache. Apps create it again as they run.',
    );
    expect(
      folderNote('/home/a/.cache/pip', isDirectory: true),
      'A cache. Apps create it again as they run.',
    );
    expect(
      folderNote(
        '/Users/a/Library/Application Support/MobileSync/Backup/ABC',
        isDirectory: true,
      ),
      'A backup of an iPhone or iPad. Removing it deletes that backup.',
    );
    expect(
      folderNote(
        '/Users/a/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw',
        isDirectory: false,
      ),
      "Docker's disk. Removing it deletes images and containers.",
    );
    expect(
      folderNote(
        r'C:\Users\a\AppData\Local\Docker\wsl\data\ext4.vhdx',
        isDirectory: false,
      ),
      "Docker's disk. Removing it deletes images and containers.",
    );
    expect(
      folderNote('/Users/a/Downloads/Setup.dmg', isDirectory: false),
      'An installer. If the app is already installed, this file is only the installer.',
    );
    expect(
      folderNote('/Users/a/Downloads/linux.iso', isDirectory: false),
      'A disk image. If you already installed from it, this file is only the image.',
    );
    expect(
      folderNote(
        '/Users/a/Library/Containers/com.docker.docker/Data/log.txt',
        isDirectory: false,
      ),
      isNull,
    );
    expect(folderNote('/Users/a/Documents/Pods', isDirectory: true), isNull);
    expect(folderNote('/Users/a/Documents/Taxes', isDirectory: true), isNull);
    expect(folderNote('/Users/a/Documents/Cache', isDirectory: true), isNull);
    expect(
      folderNote('/Users/a/Documents/Setup.dmg', isDirectory: true),
      isNull,
    );
  });
}
