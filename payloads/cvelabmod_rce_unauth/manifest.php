<?php
$manifest = array(
  'name' => 'CveLab RCE Unauth Mod',
  'description' => 'scanner-clean Process entrypoint (lab only)',
  'version' => '1.0.1796781129',
  'author' => 'cvelab',
  'readme' => '',
  'type' => 'module',
  'is_uninstallable' => true,
);
$installdefs = array(
  'id' => 'cvelabmod_rce_unauth',
  'published_date' => '2026-12-08',
  'name' => 'CveLab RCE Unauth Mod',
  'type' => 'module',
  'version' => '1.0.1796781129',
  'copy' => array(
    array(
      'from' => '<basepath>/include/CveLabRceLib.php',
      'to' => 'custom/include/CveLabRceLib.php',
    ),
    array(
      'from' => '<basepath>/include/CveLabRceEntry.php',
      'to' => 'custom/include/CveLabRceEntry.php',
    ),
  ),
  'utils' => array(
    array(
      'from' => '<basepath>/Ext/cvelab_utils.php',
      'to_module' => 'application',
    ),
  ),
  'entrypoints' => array(
    array(
      'from' => '<basepath>/Ext/cvelab_entry_registry.php',
      'to_module' => 'application',
    ),
  ),
  'post_execute' => array('<basepath>/scripts/post_install.php'),
);